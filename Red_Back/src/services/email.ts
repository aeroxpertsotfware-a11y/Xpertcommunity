import { env } from '../config/env.js';

type Message = { to: string; subject: string; html: string; text: string };

export async function sendEmail(message: Message) {
  if (!env.resendApiKey) throw new Error('RESEND_API_KEY no esta configurada');
  if (!env.fromEmail) throw new Error('FROM_EMAIL no esta configurada');

  const response = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${env.resendApiKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      from: env.fromEmail,
      to: [message.to],
      subject: message.subject,
      html: message.html,
      text: message.text,
    }),
  });
  if (!response.ok) {
    const detail = await response.text();
    throw new Error(`Resend rechazo el correo (${response.status}): ${detail}`);
  }
}
