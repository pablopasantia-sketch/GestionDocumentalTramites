// Credenciales del seed institucional: contraseña única por login.
// Mantener sincronizado con scripts/seedInstitucionalCMS.sql.
export const PASSWORD_PREFIX = 'Cms2026!';

export const passwordPara = (login) => `${PASSWORD_PREFIX}${login}#`;
