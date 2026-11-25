import { test, expect } from '@playwright/test';
import { createHmac } from 'node:crypto';

// =============================================================================
// E2E — Sprint 6: auditoría integral / seguridad de la API REST.
//
// Los casos son de solo lectura: no crean, editan ni eliminan datos del seed.
// Se usan usuarios reales del seed (admin, jcervantes, cargo054) y la API real
// en http://localhost:5000/api.
//
// Cobertura:
//   - endpoints anónimos vs. protegidos (SEC-13)
//   - JWT manipulado (SEC-13)
//   - JWT firmado sin identidad: no cae al administrador (SEC-08)
//   - rol activo del JWT (roles secundarios NO autorizan) (SEC-15)
//   - cambio de rol inválido (SEC-15)
//   - consulta pública e inyección SQL (SEC-12)
//   - política de contraseñas (SEC-01 / SEC-17)
//   - descarga anónima de PDF (SEC-14, hallazgo pendiente documentado)
//   - CORS (SEC-16)
// =============================================================================

const API_URL = 'http://localhost:5000/api';
const CORRELATIVO_BASE = 'CM-1/2026';
const PASSWORD_SEED = 'admin123';
// SEC-04: la API exige la clave JWT desde el entorno; el test la usa para firmar un token válido.
const JWT_SECRET = process.env.Jwt__Key;

async function login(request, loginUsuario, password = PASSWORD_SEED) {
  const response = await request.post(`${API_URL}/auth/login`, {
    data: { login: loginUsuario, password },
  });
  const body = await response.json();
  return { response, body, token: body?.data?.token, user: body?.data?.user };
}

async function obtenerTokenPorRol(request, loginUsuario, codigoRol, ubicacionOrgId) {
  const { token, user } = await login(request, loginUsuario);
  expect(token, `No se pudo autenticar a ${loginUsuario}`).toBeTruthy();

  const rol = user.roles.find((r) => r.rol_codigo === codigoRol);
  expect(rol, `${loginUsuario} no tiene el rol ${codigoRol}`).toBeTruthy();

  const switchResponse = await request.post(`${API_URL}/auth/switch-role`, {
    headers: { Authorization: `Bearer ${token}` },
    data: {
      rolId: rol.rol_id,
      ubicacionOrgId: ubicacionOrgId ?? rol.ubicacion_org_id,
    },
  });
  expect(switchResponse.status(), await switchResponse.text()).toBe(200);
  return (await switchResponse.json()).data.token;
}

test.describe('Sprint 6 E2E - Seguridad de API y hardening', () => {
  test('1. Endpoint anónimo: consulta pública y health disponibles; el resto exige JWT', async ({ request }) => {
    const protegidos = [
      '/tramites/1',
      '/tramites/bandeja',
      '/tramites/bandeja/resumen',
      '/tramites/stats',
      '/auth/profile',
      '/personas',
      '/roles',
      '/usuarios',
      '/usuario-roles',
      '/ubicaciones',
      '/tipos-proceso',
      '/institucional/unidades',
    ];

    for (const ruta of protegidos) {
      const response = await request.get(`${API_URL}${ruta}`);
      expect(response.status(), `GET ${ruta} debería exigir autenticación`).toBe(401);
    }

    const publica = await request.get(
      `${API_URL}/tramites/public/consulta?correlativo=${encodeURIComponent(CORRELATIVO_BASE)}&gestion=2026`
    );
    expect(publica.status(), await publica.text()).toBe(200);
    expect((await publica.json()).data.numero_correlativo).toBe(CORRELATIVO_BASE);
  });

  test('2. JWT manipulado: cualquier alteración de la firma se rechaza con 401', async ({ request }) => {
    const { token } = await login(request, 'admin');
    expect(token).toBeTruthy();

    const partes = token.split('.');
    expect(partes).toHaveLength(3);
    const ultimo = partes[2].slice(-1);
    partes[2] = partes[2].slice(0, -1) + (ultimo === 'A' ? 'B' : 'A');
    const tokenManipulado = partes.join('.');

    for (const ruta of ['/auth/profile', '/personas', '/tramites/1']) {
      const response = await request.get(`${API_URL}${ruta}`, {
        headers: { Authorization: `Bearer ${tokenManipulado}` },
      });
      expect(response.status(), `GET ${ruta} con firma alterada`).toBe(401);
    }
  });

  test('3. Multi-rol: solo el rol activo del JWT autoriza; los secundarios no escalan privilegios', async ({ request }) => {
    // jcervantes: FUNCIONARIO (activo) + ADMIN_TRAMITES (secundario), oficina 1.
    const jc = await login(request, 'jcervantes');
    expect(jc.user.roles.map((r) => r.rol_codigo)).toContain('ADMIN_TRAMITES');

    for (const ruta of ['/personas', '/roles', '/usuarios', '/usuario-roles']) {
      const response = await request.get(`${API_URL}${ruta}`, {
        headers: { Authorization: `Bearer ${jc.token}` },
      });
      expect(response.status(), `Rol secundario no debe autorizar GET ${ruta}`).toBe(403);
    }

    // Tras seleccionar ADMIN_TRAMITES, solo se abre la administración de trámites.
    const tokenTramites = await obtenerTokenPorRol(request, 'jcervantes', 'ADMIN_TRAMITES', 1);
    expect((await request.get(`${API_URL}/usuarios`, {
      headers: { Authorization: `Bearer ${tokenTramites}` },
    })).status()).toBe(200);
    expect((await request.get(`${API_URL}/personas`, {
      headers: { Authorization: `Bearer ${tokenTramites}` },
    })).status()).toBe(403);
    expect((await request.get(`${API_URL}/roles`, {
      headers: { Authorization: `Bearer ${tokenTramites}` },
    })).status()).toBe(403);

    // cargo054: FUNCIONARIO (activo) + VENTANILLA_UNICA (secundario), oficina 16.
    expect((await request.get(`${API_URL}/tipos-proceso`, {
      headers: { Authorization: `Bearer ${(await login(request, 'cargo054')).token}` },
    })).status()).toBe(403);

    const tokenVentanilla = await obtenerTokenPorRol(request, 'cargo054', 'VENTANILLA_UNICA', 16);
    expect((await request.get(`${API_URL}/tipos-proceso`, {
      headers: { Authorization: `Bearer ${tokenVentanilla}` },
    })).status()).toBe(200);
    expect((await request.post(`${API_URL}/tipos-proceso`, {
      headers: { Authorization: `Bearer ${tokenVentanilla}` },
      data: { codigo: 'NO-DEBE-CREARSE', nombre: 'Prueba no destructiva' },
    })).status()).toBe(403);

    // ADMIN_SISTEMA sí accede a la administración de personas y roles.
    const { token: adminToken } = await login(request, 'admin');
    expect((await request.get(`${API_URL}/personas`, {
      headers: { Authorization: `Bearer ${adminToken}` },
    })).status()).toBe(200);
    expect((await request.get(`${API_URL}/roles`, {
      headers: { Authorization: `Bearer ${adminToken}` },
    })).status()).toBe(200);
  });

  test('4. Cambio de rol inválido: no se puede asumir una oficina no asignada', async ({ request }) => {
    const { token, user } = await login(request, 'jcervantes');
    const rolAdminTramites = user.roles.find((r) => r.rol_codigo === 'ADMIN_TRAMITES');
    expect(rolAdminTramites).toBeTruthy();
    expect(rolAdminTramites.ubicacion_org_id).toBe(1);

    const response = await request.post(`${API_URL}/auth/switch-role`, {
      headers: { Authorization: `Bearer ${token}` },
      // Oficina 22 pertenece a ADMIN_SISTEMA, no a jcervantes.
      data: { rolId: rolAdminTramites.rol_id, ubicacionOrgId: 22 },
    });

    expect(response.status()).toBe(400);
    expect((await response.json()).message).toMatch(/no está asignada|inactiva/i);
  });

  test('5. Consulta pública parametrizada e inyección SQL: sin ejecución ni error 500', async ({ request }) => {
    const valida = await request.get(
      `${API_URL}/tramites/public/consulta?correlativo=${encodeURIComponent(CORRELATIVO_BASE)}&gestion=2026`
    );
    expect(valida.status()).toBe(200);
    expect((await valida.json()).data.numero_correlativo).toBe(CORRELATIVO_BASE);

    const sinCorrelativo = await request.get(`${API_URL}/tramites/public/consulta?gestion=2026`);
    expect(sinCorrelativo.status()).toBe(400);

    const payloads = [
      "' OR 1=1--",
      "CM-1/2026'; DROP TABLE dbo.tramites;--",
      "%' OR '%'='",
    ];
    for (const payload of payloads) {
      const response = await request.get(
        `${API_URL}/tramites/public/consulta?correlativo=${encodeURIComponent(payload)}&gestion=2026`
      );
      expect(response.status(), `Payload: ${payload}`).toBe(404);
      const cuerpo = await response.json();
      expect(cuerpo.success).toBe(false);
      expect(cuerpo.message).toMatch(/No se encontró/i);
      // El mensaje puede ecoar el payload; lo que no debe aparecer es una
      // excepción de base de datos ni un stack trace.
      expect(JSON.stringify(cuerpo)).not.toMatch(
        /SqlException|System\.Data\.SqlClient|Microsoft\.Data\.SqlClient|SQL Server|stack trace|\n\s+at /i
      );
    }

    // La consulta legítima sigue funcionando después de los payloads (no hubo daemon ni borrado).
    const posterior = await request.get(
      `${API_URL}/tramites/public/consulta?correlativo=${encodeURIComponent(CORRELATIVO_BASE)}&gestion=2026`
    );
    expect(posterior.status()).toBe(200);
  });

  test('6. Contraseña: credencial inválida se rechaza y no entrega token', async ({ request }) => {
    const response = await request.post(`${API_URL}/auth/login`, {
      data: { login: 'admin', password: 'contraseña-incorrecta' },
    });

    expect(response.status()).toBe(401);
    const body = await response.json();
    expect(body.success).toBe(false);
    expect(body.data?.token).toBeFalsy();

    const correcta = await login(request, 'admin');
    expect(correcta.response.status()).toBe(200);
    expect(correcta.token).toBeTruthy();
  });

  test('7. PDF: listar y subir exigen JWT; descargar sigue anónimo (SEC-14 pendiente)', async ({ request }) => {
    const listadoAnonimo = await request.get(`${API_URL}/tramites/1/adjuntos`);
    expect(listadoAnonimo.status()).toBe(401);

    const subidaAnonima = await request.post(`${API_URL}/tramites/1/adjuntos`, {
      multipart: { files: { name: 'prueba.pdf', mimeType: 'application/pdf', buffer: Buffer.from('%PDF-1.4') } },
    });
    expect(subidaAnonima.status()).toBe(401);

    // SEC-14 (hallazgo pendiente): la descarga y el visor siguen siendo anónimos.
    // El test documenta el comportamiento actual; debe invertirse a 401 cuando
    // se implemente el enlace con token de acceso controlado.
    const descarga = await request.get(`${API_URL}/adjuntos/1/descargar`);
    expect(descarga.status(), 'SEC-14: la descarga todavía no exige token').toBe(200);
    expect(descarga.headers()['content-type']).toContain('application/pdf');

    const visor = await request.get(`${API_URL}/adjuntos/1/ver`);
    expect(visor.status(), 'SEC-14: el visor todavía no exige token').toBe(200);
  });

  test('8. CORS: solo se reflejan orígenes autorizados', async ({ request }) => {
    const permitido = await request.get(`${API_URL}/health`, {
      headers: { Origin: 'http://localhost:5173' },
    });
    expect(permitido.status()).toBe(200);
    expect(permitido.headers()['access-control-allow-origin']).toBe('http://localhost:5173');

    const externo = await request.get(`${API_URL}/health`, {
      headers: { Origin: 'http://evil.example' },
    });
    expect(externo.status()).toBe(200);
    expect(externo.headers()['access-control-allow-origin']).toBeFalsy();

    const preflight = await request.fetch(`${API_URL}/tramites/bandeja`, {
      method: 'OPTIONS',
      headers: {
        Origin: 'http://evil.example',
        'Access-Control-Request-Method': 'GET',
        'Access-Control-Request-Headers': 'authorization',
      },
    });
    expect(preflight.headers()['access-control-allow-origin']).toBeFalsy();
  });

  test('9. JWT con firma válida pero sin userId/sub: se rechaza con 401 (SEC-08)', async ({ request }) => {
    expect(JWT_SECRET, 'Exporta Jwt__Key antes de ejecutar los E2E (SEC-04)').toBeTruthy();

    const { token } = await login(request, 'admin');
    expect(token).toBeTruthy();

    const [headerB64, payloadB64] = token.split('.');
    const payload = JSON.parse(Buffer.from(payloadB64, 'base64url').toString('utf8'));
    delete payload.userId;
    delete payload.sub;
    delete payload['http://schemas.microsoft.com/ws/2008/06/identity/claims/nameidentifier'];

    const unsigned = `${headerB64}.${Buffer.from(JSON.stringify(payload)).toString('base64url')}`;
    const firma = createHmac('sha256', JWT_SECRET).update(unsigned).digest('base64url');
    const tokenSinIdentidad = `${unsigned}.${firma}`;

    // La firma es correcta, pero ningún endpoint debe asumir al usuario 1 (admin).
    for (const ruta of ['/tramites/bandeja', '/auth/profile']) {
      const response = await request.get(`${API_URL}${ruta}`, {
        headers: { Authorization: `Bearer ${tokenSinIdentidad}` },
      });
      expect(response.status(), `GET ${ruta} con JWT sin userId`).toBe(401);
      const cuerpo = await response.json();
      expect(cuerpo.success).toBe(false);
      expect(JSON.stringify(cuerpo)).not.toMatch(/SqlException|System\.Data|stack trace/i);
    }
  });
});
