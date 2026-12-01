import axios from 'axios';

const API_BASE_URL = import.meta.env.VITE_API_URL || 'http://localhost:5000/api';

const api = axios.create({
  baseURL: API_BASE_URL,
  headers: {
    'Content-Type': 'application/json',
  },
  timeout: 10000,
});

// Interceptor para inyectar token JWT automáticamente
api.interceptors.request.use(
  (config) => {
    const token = localStorage.getItem('gestion_doc_token');
    if (token) {
      config.headers.Authorization = `Bearer ${token}`;
    }
    return config;
  },
  (error) => Promise.reject(error)
);

// Interceptor para manejo unificado de errores
api.interceptors.response.use(
  (response) => response,
  (error) => {
    if (error.response && error.response.status === 401) {
      // Si la sesión expiró y no estamos ya en login, limpiar storage
      if (window.location.pathname !== '/login') {
        localStorage.removeItem('gestion_doc_token');
        localStorage.removeItem('gestion_doc_user');
      }
    }
    return Promise.reject(error);
  }
);

// Servicios de Diagnóstico y Salud
export const healthService = {
  getHealth: async () => {
    const response = await api.get('/health');
    return response.data;
  },
};

// Servicios de Autenticación
export const authService = {
  login: async (credentials) => {
    const response = await api.post('/auth/login', credentials);
    return response.data;
  },
  getProfile: async () => {
    const response = await api.get('/auth/profile');
    return response.data;
  },
  changePassword: async (data) => {
    const response = await api.post('/auth/change-password', data);
    return response.data;
  },
  switchRole: async (data) => {
    const response = await api.post('/auth/switch-role', data);
    return response.data;
  },
};

// Servicios de Personas (RF-02.1)
export const personasService = {
  getAll: async (params = {}) => {
    const response = await api.get('/personas', { params });
    return response.data;
  },
  getById: async (id) => {
    const response = await api.get(`/personas/${id}`);
    return response.data;
  },
  create: async (data) => {
    const response = await api.post('/personas', data);
    return response.data;
  },
  update: async (id, data) => {
    const response = await api.put(`/personas/${id}`, data);
    return response.data;
  },
  delete: async (id) => {
    const response = await api.delete(`/personas/${id}`);
    return response.data;
  },
  reactivar: async (id) => {
    const response = await api.patch(`/personas/${id}/reactivar`);
    return response.data;
  },
};

// Servicios de Usuarios (RF-02.2)
export const usuariosService = {
  getAll: async (params = {}) => {
    const response = await api.get('/usuarios', { params });
    return response.data;
  },
  getById: async (id) => {
    const response = await api.get(`/usuarios/${id}`);
    return response.data;
  },
  create: async (data) => {
    const response = await api.post('/usuarios', data);
    return response.data;
  },
  update: async (id, data) => {
    const response = await api.put(`/usuarios/${id}`, data);
    return response.data;
  },
  resetPassword: async (id, newPassword) => {
    const response = await api.post(`/usuarios/${id}/reset-password`, { newPassword });
    return response.data;
  },
  delete: async (id) => {
    const response = await api.delete(`/usuarios/${id}`);
    return response.data;
  },
  reactivar: async (id) => {
    const response = await api.patch(`/usuarios/${id}/reactivar`);
    return response.data;
  },
};

// Servicios de Roles (RF-02.3)
export const rolesService = {
  getAll: async (params = {}) => {
    const response = await api.get('/roles', { params });
    return response.data;
  },
  getById: async (id) => {
    const response = await api.get(`/roles/${id}`);
    return response.data;
  },
  create: async (data) => {
    const response = await api.post('/roles', data);
    return response.data;
  },
  update: async (id, data) => {
    const response = await api.put(`/roles/${id}`, data);
    return response.data;
  },
  delete: async (id) => {
    const response = await api.delete(`/roles/${id}`);
    return response.data;
  },
};

// Servicios de Usuario-Rol (RF-02.4 y RF-02.5)
export const usuarioRolesService = {
  getAll: async (params = {}) => {
    const response = await api.get('/usuario-roles', { params });
    return response.data;
  },
  getByUsuario: async (usuarioId) => {
    const response = await api.get(`/usuario-roles/usuario/${usuarioId}`);
    return response.data;
  },
  assign: async (data) => {
    const response = await api.post('/usuario-roles', data);
    return response.data;
  },
  update: async (id, data) => {
    const response = await api.put(`/usuario-roles/${id}`, data);
    return response.data;
  },
  setPrincipal: async (id) => {
    const response = await api.patch(`/usuario-roles/${id}/principal`);
    return response.data;
  },
  delete: async (id) => {
    const response = await api.delete(`/usuario-roles/${id}`);
    return response.data;
  },
};

// Servicios de Ubicaciones Orgánicas (Oficinas / Organigrama) — RF-02.6
export const ubicacionesService = {
  getAll: async (params = {}) => {
    const response = await api.get('/ubicaciones', { params });
    return response.data;
  },
  getArbol: async () => {
    const response = await api.get('/ubicaciones/arbol');
    return response.data;
  },
  getById: async (id) => {
    const response = await api.get(`/ubicaciones/${id}`);
    return response.data;
  },
  create: async (data) => {
    const response = await api.post('/ubicaciones', data);
    return response.data;
  },
  update: async (id, data) => {
    const response = await api.put(`/ubicaciones/${id}`, data);
    return response.data;
  },
  delete: async (id) => {
    const response = await api.delete(`/ubicaciones/${id}`);
    return response.data;
  },
  reactivar: async (id) => {
    const response = await api.patch(`/ubicaciones/${id}/reactivar`);
    return response.data;
  },
};

// Servicios de Trámites y Workflow (RF-09.1, RF-10)
export const tramitesService = {
  consultaPublica: async (correlativo, gestion) => {
    const response = await api.get('/tramites/public/consulta', {
      params: { correlativo, gestion }
    });
    return response.data;
  },
  getAll: async (params = {}) => {
    const response = await api.get('/tramites', { params });
    return response.data;
  },
  getById: async (id) => {
    const response = await api.get(`/tramites/${id}`);
    return response.data;
  },
  getNextCorrelativo: async (tipoProcesoId, gestion) => {
    const response = await api.get('/tramites/next-correlativo', {
      params: { tipo_proceso_id: tipoProcesoId, gestion }
    });
    return response.data;
  },
  create: async (data) => {
    const response = await api.post('/tramites', data);
    return response.data;
  },
  getStats: async (gestion) => {
    const response = await api.get('/tramites/stats', { params: { gestion } });
    return response.data;
  },
  anular: async (id, motivo) => {
    const response = await api.post(`/tramites/${id}/anular`, { motivo });
    return response.data;
  },
  bloquear: async (id, motivo) => {
    const response = await api.post(`/tramites/${id}/bloquear`, { motivo });
    return response.data;
  },
  desbloquear: async (id, motivo) => {
    const response = await api.post(`/tramites/${id}/desbloquear`, { motivo });
    return response.data;
  },
  habilitar: async (id, motivo) => {
    const response = await api.post(`/tramites/${id}/habilitar`, { motivo });
    return response.data;
  },
  getBusquedaAvanzada: async (params = {}) => {
    const response = await api.get('/tramites/busqueda-avanzada', { params });
    return response.data;
  },
  // Métodos del Escritorio Virtual (Sprint 3 - RF-04)
  getBandeja: async (params = {}) => {
    const response = await api.get('/tramites/bandeja', { params });
    return response.data;
  },
  getBandejaResumen: async (params = {}) => {
    const response = await api.get('/tramites/bandeja/resumen', { params });
    return response.data;
  },
  recepcionar: async (id, data = {}) => {
    const response = await api.post(`/tramites/${id}/recepcionar`, data);
    return response.data;
  },
  derivar: async (id, data) => {
    const response = await api.post(`/tramites/${id}/derivar`, data);
    return response.data;
  },
  avanzar: async (id, data) => {
    const response = await api.post(`/tramites/${id}/avanzar`, data);
    return response.data;
  },
  retroceder: async (id, data) => {
    const response = await api.post(`/tramites/${id}/retroceder`, data);
    return response.data;
  },
  devolver: async (id, data) => {
    const response = await api.post(`/tramites/${id}/devolver`, data);
    return response.data;
  },
  marcarAtendido: async (id, data) => {
    const response = await api.post(`/tramites/${id}/atender`, data);
    return response.data;
  },
  atender: async (id, data) => {
    const response = await api.post(`/tramites/${id}/atender`, data);
    return response.data;
  },
  // Circuito Plenario, Firmas Duales Concurrentes y Despacho Final CMS
  iniciarInforme: async (id, data) => {
    const response = await api.post(`/tramites/${id}/iniciar-informe`, data);
    return response.data;
  },
  concluirInforme: async (id, data = {}) => {
    const response = await api.post(`/tramites/${id}/concluir-informe`, data);
    return response.data;
  },
  registrarAprobacionPleno: async (id, data) => {
    const response = await api.post(`/tramites/${id}/pleno/aprobacion`, data);
    return response.data;
  },
  registrarFirmaDual: async (id, data) => {
    const response = await api.post(`/tramites/${id}/firmas-duales`, data);
    return response.data;
  },
  despachoFinal: async (id, data) => {
    const response = await api.post(`/tramites/${id}/despacho-final`, data);
    return response.data;
  }
};

// Servicios de Reportes y Transparencia (RF-12 / Sprint 5)
export const reportesService = {
  getPendientesFuncionario: async ({ funcionarioId, gestion, fechaCorte } = {}) => {
    const params = {};
    if (funcionarioId) params.funcionario_id = funcionarioId;
    if (gestion) params.gestion = gestion;
    if (fechaCorte) params.fecha_corte = fechaCorte;

    const response = await api.get('/reportes/pendientes-funcionario', { params });
    return response.data;
  }
};

// Servicios de Tipos de Proceso (Admin Trámites)
export const tiposProcesoService = {
  getAll: async (params = {}) => {
    const response = await api.get('/tipos-proceso', { params });
    return response.data;
  },
  getById: async (id) => {
    const response = await api.get(`/tipos-proceso/${id}`);
    return response.data;
  },
  create: async (data) => {
    const response = await api.post('/tipos-proceso', data);
    return response.data;
  },
  update: async (id, data) => {
    const response = await api.put(`/tipos-proceso/${id}`, data);
    return response.data;
  },
  delete: async (id) => {
    const response = await api.delete(`/tipos-proceso/${id}`);
    return response.data;
  },
  toggleActivo: async (id) => {
    const response = await api.patch(`/tipos-proceso/${id}/toggle-activo`);
    return response.data;
  }
};

// Servicios Institucionales (Sprint 2 - DB_TRAMITES_EXTERNOS: TUnidad, TCargo, TEmpleados)
export const institucionalService = {
  getUnidades: async (params = {}) => {
    const response = await api.get('/institucional/unidades', { params });
    return response.data;
  },
  createUnidad: async (data) => {
    const response = await api.post('/institucional/unidades', data);
    return response.data;
  },
  updateUnidad: async (codU, data) => {
    const response = await api.put(`/institucional/unidades/${codU}`, data);
    return response.data;
  },
  deleteUnidad: async (codU) => {
    const response = await api.delete(`/institucional/unidades/${codU}`);
    return response.data;
  },

  getCargos: async (params = {}) => {
    const response = await api.get('/institucional/cargos', { params });
    return response.data;
  },
  createCargo: async (data) => {
    const response = await api.post('/institucional/cargos', data);
    return response.data;
  },
  updateCargo: async (codCargo, data) => {
    const response = await api.put(`/institucional/cargos/${codCargo}`, data);
    return response.data;
  },
  deleteCargo: async (codCargo) => {
    const response = await api.delete(`/institucional/cargos/${codCargo}`);
    return response.data;
  },

  getEmpleados: async (params = {}) => {
    const response = await api.get('/institucional/empleados', { params });
    return response.data;
  },
  getEmpleadoPorCi: async (ci) => {
    const response = await api.get(`/institucional/empleados/${ci}`);
    return response.data;
  },
  seed: async () => {
    const response = await api.post('/institucional/seed');
    return response.data;
  },
};

// Servicios de Documentos Digitales y Adjuntos PDF (RF-07)
const nombreDesdeContentDisposition = (disposition, fallback = 'documento.pdf') => {
  if (!disposition) return fallback;

  const utf8 = /filename\*=UTF-8''([^;]+)/i.exec(disposition);
  if (utf8?.[1]) {
    try {
      return decodeURIComponent(utf8[1]);
    } catch {
      return utf8[1];
    }
  }

  const ascii = /filename="?([^";]+)"?/i.exec(disposition);
  return ascii?.[1] || fallback;
};

const guardarBlob = (blob, nombre) => {
  const url = URL.createObjectURL(blob);
  const enlace = document.createElement('a');
  enlace.href = url;
  enlace.download = nombre || 'documento.pdf';
  document.body.appendChild(enlace);
  enlace.click();
  enlace.remove();
  setTimeout(() => URL.revokeObjectURL(url), 15000);
};

export const adjuntosService = {
  upload: async (tramiteId, formData) => {
    const response = await api.post(`/tramites/${tramiteId}/adjuntos`, formData, {
      headers: {
        'Content-Type': 'multipart/form-data'
      }
    });
    return response.data;
  },
  getByTramite: async (tramiteId) => {
    const response = await api.get(`/tramites/${tramiteId}/adjuntos`);
    return response.data;
  },
  delete: async (id) => {
    const response = await api.delete(`/adjuntos/${id}`);
    return response.data;
  },
  // SEC-14: descarga autenticada con JWT (no usa enlaces públicos).
  descargar: async (id, nombreSugerido) => {
    const response = await api.get(`/adjuntos/${id}/descargar`, {
      responseType: 'blob',
      timeout: 60000
    });
    const nombre = nombreDesdeContentDisposition(
      response.headers['content-disposition'],
      nombreSugerido || 'documento.pdf'
    );
    guardarBlob(response.data, nombre);
  },
  // SEC-14: previsualización autenticada; el PDF se abre desde un blob local.
  ver: async (id) => {
    const response = await api.get(`/adjuntos/${id}/ver`, {
      responseType: 'blob',
      timeout: 60000
    });
    const blob = new Blob([response.data], {
      type: response.headers['content-type'] || 'application/pdf'
    });
    const url = URL.createObjectURL(blob);
    // El blob es local y del mismo origen; se abre en una pestaña nueva.
    // (no usar 'noopener': en ese caso window.open devuelve null y siempre descargaría).
    const ventana = window.open(url, '_blank');
    if (!ventana) {
      guardarBlob(blob, `adjunto-${id}.pdf`);
    }
    setTimeout(() => URL.revokeObjectURL(url), 60000);
  }
};

export default api;
