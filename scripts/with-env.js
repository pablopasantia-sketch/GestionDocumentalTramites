#!/usr/bin/env node
/**
 * Ejecuta un comando cargando el .env del repositorio (secretos locales).
 *
 * Funciona con cualquier shell, incluso terminales abiertas antes de configurar
 * las variables de entorno. Los valores ya presentes en process.env tienen
 * prioridad, así que es posible sobreescribirlos desde el exterior.
 *
 * Uso: node ../scripts/with-env.js <comando> [argumentos...]
 */

const path = require('path');
const fs = require('fs');
const { spawn } = require('child_process');

const envPath = path.resolve(__dirname, '..', '.env');
const [command, ...args] = process.argv.slice(2);

if (!command) {
  console.error('Uso: node scripts/with-env.js <comando> [argumentos...]');
  process.exit(1);
}

if (fs.existsSync(envPath)) {
  const contenido = fs.readFileSync(envPath, 'utf-8');
  for (const linea of contenido.split(/\r?\n/)) {
    const text = linea.trim();
    if (!text || text.startsWith('#')) continue;

    const separador = text.indexOf('=');
    if (separador === -1) continue;

    const clave = text.slice(0, separador).trim();
    let valor = text.slice(separador + 1).trim();
    if ((valor.startsWith("'") && valor.endsWith("'")) ||
        (valor.startsWith('"') && valor.endsWith('"'))) {
      valor = valor.slice(1, -1);
    }

    if (clave && process.env[clave] === undefined) {
      process.env[clave] = valor;
    }
  }
}

const hijo = spawn(command, args, { stdio: 'inherit', env: process.env });
hijo.on('error', (err) => {
  console.error(`No se pudo ejecutar '${command}': ${err.message}`);
  process.exit(1);
});
hijo.on('exit', (code, signal) => {
  if (signal) {
    process.kill(process.pid, signal);
  } else {
    process.exit(code ?? 0);
  }
});
