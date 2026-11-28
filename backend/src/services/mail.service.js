const env = require('../config/env');

/**
 * E-posta gönderimi (şimdilik sadece şifre sıfırlama kodu).
 * nodemailer, SMTP ayarlıysa yüklenir; böylece paket kurulmadan da sunucu çalışır.
 * Herhangi bir SMTP sağlayıcısı kullanılabilir (Gmail uygulama şifresi, Yandex, Brevo, Mailgun, ...).
 */
let transport = null;

function isConfigured() {
  return Boolean(env.smtp.host && env.smtp.from);
}

function getTransport() {
  if (transport) return transport;
  // eslint-disable-next-line global-require
  const nodemailer = require('nodemailer');
  transport = nodemailer.createTransport({
    host: env.smtp.host,
    port: env.smtp.port,
    secure: env.smtp.secure,
    auth: env.smtp.user ? { user: env.smtp.user, pass: env.smtp.pass } : undefined,
  });
  return transport;
}

const APP = 'Hatay Mobil Esnafım';

async function send({ to, subject, text, html }) {
  if (!isConfigured()) {
    if (!env.isProd) {
      console.log(`\n[E-POSTA — geliştirme modu, gönderilmedi]\nKime: ${to}\nKonu: ${subject}\n${text}\n`);
      return;
    }
    throw new Error('SMTP ayarlı değil (SMTP_HOST / SMTP_FROM)');
  }
  await getTransport().sendMail({ from: `"${APP}" <${env.smtp.from}>`, to, subject, text, html });
}

function sendPasswordResetCode(user, code) {
  const text =
    `Merhaba ${user.name},\n\n` +
    `${APP} hesabınız için şifre sıfırlama kodunuz: ${code}\n\n` +
    'Kod 15 dakika geçerlidir. Bu isteği siz yapmadıysanız bu e-postayı dikkate almayın; şifreniz değişmez.\n';
  const html = `<!doctype html><html lang="tr"><body style="font-family:Arial,sans-serif;background:#F6F7F9;padding:24px;color:#1C2024">
<div style="max-width:460px;margin:auto;background:#fff;border-radius:12px;padding:28px;border:1px solid #E6E8EB">
<h2 style="margin:0 0 12px;color:#C9481C">${APP}</h2>
<p>Merhaba ${escapeHtml(user.name)},</p>
<p>Hesabınız için şifre sıfırlama kodunuz:</p>
<p style="font-size:32px;font-weight:bold;letter-spacing:8px;margin:18px 0;text-align:center">${code}</p>
<p style="color:#6B7280;font-size:14px">Kod 15 dakika geçerlidir. Bu isteği siz yapmadıysanız bu e-postayı dikkate almayın; şifreniz değişmez.</p>
</div></body></html>`;
  return send({ to: user.email, subject: `${APP} şifre sıfırlama kodu: ${code}`, text, html });
}

const escapeHtml = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

module.exports = { isConfigured, sendPasswordResetCode };
