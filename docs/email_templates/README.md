# Firebase email templates

`verify_email.html` is the body for Firebase Console → Authentication →
Templates → **Email address verification**. It is the email the sign-in
confirmation (LoginVerificationScreen, "verify by email") sends.

- Sender name: `NEXUS`, From: `noreply`
- Subject: `🔐 تأكيد تسجيل الدخول إلى NEXUS`
- Replace `LOGO_URL` with the Storage download URL of
  `assets/resources/nexus_logo_circle.png` (the token link).
- The Message box only becomes editable once custom **SMTP settings** are
  configured in the same Templates page.

`preview.png` shows how it renders.
