// Sends NEXUS's designed emails (templates/*.html, logo inline) through the
// SMTP account kept in Secret Manager:
//   firebase functions:secrets:set SMTP_USER   (you@gmail.com)
//   firebase functions:secrets:set SMTP_PASS   (16-letter Google app password)
// SMTP_HOST / SMTP_PORT may be set in functions/.env (default
// smtp.gmail.com:465). A function that sends mail must list
// MAIL_SECRETS in its runWith({ secrets }).

const fs = require("node:fs");
const path = require("node:path");
const nodemailer = require("nodemailer");

const MAIL_SECRETS = ["SMTP_USER", "SMTP_PASS"];
const TEMPLATE_DIR = path.join(__dirname, "templates");

const escapeHtml = (v) => String(v).replace(/[&<>"']/g, (c) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;",
})[c]);

// Fills %NAME% placeholders with escaped values. Blocks marked
// <!--NAME-->…<!--/NAME--> are dropped unless options.keep lists NAME.
function render(template, values, { keep = [] } = {}) {
  let html = fs.readFileSync(path.join(TEMPLATE_DIR, template), "utf8");
  html = html.replace(/<!--([A-Z]+)-->([\s\S]*?)<!--\/\1-->\n?/g,
    (_m, name, body) => (keep.includes(name) ? body : ""));
  for (const [key, value] of Object.entries(values)) {
    html = html.replaceAll(`%${key}%`, escapeHtml(value));
  }
  return html;
}

// Returns false when no account is configured, true once the mail is sent.
async function sendMail({ to, subject, text, html }) {
  // Pasted values often carry stray spaces or a newline; an app password is
  // shown as four groups of four letters, and Gmail wants the 16 letters.
  const user = (process.env.SMTP_USER || "").trim();
  const pass = (process.env.SMTP_PASS || "").replace(/\s/g, "");
  if (!user || !pass) return false;
  const port = Number(process.env.SMTP_PORT || 465);
  const transport = nodemailer.createTransport({
    host: process.env.SMTP_HOST || "smtp.gmail.com",
    port,
    secure: port === 465,
    auth: { user, pass },
  });
  await transport.sendMail({
    from: { name: "NEXUS", address: user },
    to,
    subject,
    text,
    html,
    attachments: [{
      filename: "nexus.png",
      path: path.join(TEMPLATE_DIR, "nexus_logo_circle.png"),
      cid: "nexus-logo",
    }],
  });
  return true;
}

module.exports = { MAIL_SECRETS, escapeHtml, render, sendMail };
