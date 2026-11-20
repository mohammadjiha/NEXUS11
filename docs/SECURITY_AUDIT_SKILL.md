# أداة الفحص الأمني من Cloudflare (security-audit)

هذه الـskill التي نشرتها Cloudflare مجاناً (رخصة MIT)، وهي نفسها التي بدأ منها نظام Cloudflare لاكتشاف الثغرات.
المصدر: https://github.com/cloudflare/security-audit-skill (النسخة `c1c8a8c`).

تم تثبيتها بالأمر:

```bash
npx skills add https://github.com/cloudflare/security-audit-skill --skill security-audit
```

مكانها في المشروع: `.agents/skills/security-audit/`، ومعها رابط في `.claude/skills/security-audit` حتى يراها Claude Code.
راجعتُ ملفاتها قبل الإضافة: كلها تعليمات Markdown، وملفا التحقق `validate-*.cjs` لا يتصلان بالشبكة ولا يشغّلان أوامر.

## كيف تعمل (6 مراحل)

1. **الخريطة:** ترسم المعمارية وحدود الثقة وكل مداخل البيانات (`architecture.md` و`coverage-ledger.json`).
2. **الصيد:** عدة agents منفصلة، كل واحد يفحص منطقة (تسجيل الدخول، الـAPI، الرفع، المدفوعات، قاعدة البيانات، الأدمن).
3. **الإثبات:** كل مشكلة يأخذها agent جديد لم يرها من قبل ويحاول نفيها.
4. **findings.json:** فقط ما ثبت يدخل كـ`confirmed`، والباقي `needs_validation` أو `rejected`.
5. **تحقق مستقل** من كل سجل نهائي.
6. **التقرير:** `REPORT.md` و`FINDINGS-DETAIL.md` و`NEEDS-VALIDATION.md`.

القاعدة: الذي يجد المشكلة ليس هو الذي يحكم عليها.

## التشغيل

في Claude Code داخل المشروع اكتب مثلاً:

```
/security-audit اعمل فحص أمني كامل للمشروع
```

النتائج تُكتب خارج المستودع افتراضياً في `~/security-audit-skill/NEXUS11/run-<N>`.
الفحص الكامل يشغّل agents كثيرة، فيأخذ وقتاً واستهلاكاً أكبر من المراجعة العادية.

الفحص السابق في PR #215 (`docs/SECURITY_AUDIT_2026-11.md`) طبّق الفكرة يدوياً بمرحلتين على القواعد والدوال. هذه الأداة هي النسخة الكاملة منها.
