# برومت بناء موقع NEXUS — مستوى احترافي ($10k)

> **ما هذا؟** برومت (brief) جاهز تسلّمه لمساعد برمجة مثل **Cursor** أو **Claude** لبناء موقع تسويقي (Landing) فاخر، ثنائي اللغة (عربي RTL + إنجليزي LTR)، بحركات أنيقة وأداء عالٍ على كل الأجهزة.
>
> **كيف تستخدمه؟**
> 1. انسخ **القسم الثاني بالكامل (THE MASTER PROMPT)** والصقه في Cursor/Claude كأول رسالة.
> 2. المساعد سيسألك أسئلة توضيحية أو يبدأ البناء مباشرة.
> 3. القسم الثالث (شرح عربي) لك أنت فقط — يشرح لماذا كل جزء موجود، لتعدّله إذا رغبت.
>
> الأقسام أدناه: (1) نظرة سريعة — (2) البرومت الكامل بالإنجليزية للنسخ — (3) شرح عربي لكل جزء.

---

## 1) نظرة سريعة (للفهم فقط)

- **النوع:** موقع تسويقي صفحة واحدة (Landing) عالي التحويل.
- **اللغة:** عربي + إنجليزي مع زر تبديل، ودعم كامل RTL/LTR.
- **التقنية المقترحة:** Next.js 14 (App Router) + TypeScript + Tailwind CSS + Framer Motion.
- **الهوية:** أسود `#1C1C1E`، أزرق `#007AFF`، رمادي فاتح `#F5F5F7` — أسلوب Apple/iOS.
- **المعيار:** أداء 90+ في Lighthouse، حركات ناعمة، متجاوب بالكامل، وصول (a11y) وSEO.

---

## 2) THE MASTER PROMPT — انسخ من هنا 👇

```markdown
# ROLE
You are a senior front-end engineer + UI/UX designer building a premium,
agency-quality ($10k) marketing landing site. Ship production-ready code,
not a prototype. Prioritize craft: spacing, motion, and detail.

# PROJECT
Build the official marketing website for a mobile app called **NEXUS**.

NEXUS is an all-in-one **fitness & gym-management platform** (iOS + Android).
It unites three experiences in one app via role-based access:
1. Trainee (player): personalized workout & nutrition plans, an AI coach,
   full progress tracking.
2. Coach: tools to build clients' plans, monitor them live, commission system.
3. Gym owner / admin: full dashboard to manage members, subscriptions,
   coaches, and financial reports.

Target audience: individual trainees, personal trainers, and gym/club owners
(primary market: Arabic-speaking, MENA region).

Brand tone: professional, motivating, modern, clean, confident.

# CORE FEATURES (use these as the site's content — do not invent features)
- **AI Coach** (powered by Google Gemini): live chat, real-time analysis,
  auto-generated plans, a Live mode, smart performance reports, plus a
  human-coach chat.
- **Smart Nutrition**: AI camera food-scanner, large food database, daily
  meal plans, 90+ ready detailed diet plans, meal templates & custom builder,
  meal tracking, meal timing, supplement tracker, full nutrition history.
- **Smart Workout**: live workout session with camera-based motion & rep
  tracking (ML Kit Pose Detection), weekly Split Wizard, exercise selection,
  quick log, routine overview.
- **Exercise Library**: 500+ exercises with details, instructions, and video.
- **Wearables**: connect smartwatches, heart-rate monitoring, health dashboard
  (Apple Health / Google Fit).
- **Coach Tools**: dashboard, live player monitoring, client nutrition control,
  workout builder, member management.
- **Gym & Admin**: admin dashboard, bulk player import from Excel, gym creation,
  shop-product management, invoices, financial reports.
- **NEXUS Shop**: built-in supplements/products store with order management.
- **Gamification**: points & achievements (Gamma Club).
- **Community**: social feed connecting members and coaches.
- **Payments**: Stripe payments, subscriptions, commission history, invoices.

# STACK & ARCHITECTURE
- Next.js 14 (App Router) + TypeScript.
- Tailwind CSS for styling (use CSS variables for the design tokens below).
- Framer Motion for all animations.
- next-intl (or equivalent) for i18n. **Two locales: `ar` (default, dir=rtl)
  and `en` (dir=ltr)** with a visible language toggle in the header.
  The <html> `lang` and `dir` must switch correctly per locale.
- lucide-react for icons. Self-host fonts (see typography).
- No backend needed; contact form posts to a placeholder endpoint
  (env var `NEXT_PUBLIC_FORM_ENDPOINT`) — wire it to Formspree-style later.
- Clean component structure: /components, /sections, /lib, /messages (i18n).

# DESIGN SYSTEM (tokens — implement as CSS variables)
Colors:
  --ink:        #1C1C1E   (primary text / dark surfaces)
  --ink-2:      #3A3A3C
  --muted:      #6E6E73
  --bg:         #F5F5F7   (page background)
  --card:       #FFFFFF
  --line:       #E5E5EA   (borders)
  --blue:       #007AFF   (accent / CTAs)
  --blue-dark:  #0A84FF   (accent in dark sections)
  --black:      #000000   (dark-mode surface)
  --gradient:   linear-gradient(135deg,#007AFF 0%,#0A84FF 45%,#1C1C1E 120%)
Radii: cards 20px, buttons 14px, pills 999px.
Shadows: soft, low-opacity (e.g. 0 10px 40px rgba(0,0,0,.08)). No harsh borders.
Spacing: generous whitespace, 8px base scale, sections ~96px vertical padding.
Style language: Apple/iOS minimalism — lots of air, crisp type, subtle depth.
Support a dark theme (pure black #000 surfaces) as an optional toggle.

# TYPOGRAPHY
- Arabic: "Tajawal" or "IBM Plex Sans Arabic" (weights 400/500/700/800/900).
- Latin: "Inter" or SF-like system font (same weight range).
- Fluid type scale using clamp(). Display headings 900 weight, tight tracking.
- Ensure the correct font renders per locale/direction.

# SITEMAP / SECTIONS (single page, in this order)
1. **Sticky glass navbar**: logo "NEXUS", nav links, language toggle,
   theme toggle, primary CTA "Download / حمّل التطبيق". Collapses to a
   mobile menu.
2. **Hero**: bold headline + subhead, App Store & Google Play buttons,
   trust stats (90+ diet plans, 500+ exercises, 4.9★), and an animated
   iPhone mockup showing the app dashboard (rings, workout card, nutrition
   card, heart-rate card). Add 2 floating glass badges that gently float.
3. **Logo/stats strip** (dark band): 3–4 key metrics.
4. **Features grid**: 8 feature cards (AI Coach, Smart Nutrition, Smart
   Workout, Wearables, Gamification, Shop, Community, Gym Management) with
   icon, title, description, and a short checklist. Hover lift.
5. **"Who is NEXUS for?"** — tabbed section with 3 tabs: Trainees / Coaches /
   Gym Owners. Each tab shows a benefit list + a gradient visual card.
6. **Deep-dive rows** (alternating left/right, 3 rows): AI Coach (with a
   simulated chat UI), Smart Nutrition (with animated macro bars + food-scanner
   card), Smart Workout (with a weekly program list). These are the "wow"
   sections — make the mock UIs feel real.
7. **How it works**: 4 numbered steps (Download → Set your goal → Get your
   plan → Track & progress).
8. **Pricing**: 3 tiers (Trainee = Free, Pro = highlighted, Gym = Contact).
   Prices as editable placeholders.
9. **Testimonials**: 3 star-rated cards (trainee, coach, gym owner).
10. **FAQ**: 6 accordion items.
11. **CTA band** (full gradient): headline + store buttons.
12. **Contact**: info column (email, WhatsApp, socials) + a working form.
13. **Footer**: brand, link columns, store links, copyright.

# CONTENT
Write all copy yourself in BOTH Arabic and English, based strictly on the
features above. Arabic is primary. Keep it punchy and benefit-driven, not
generic. Use realistic numbers from the feature list. Placeholders to leave
editable (mark clearly): App Store URL, Google Play URL, WhatsApp number,
email, social links, prices.

# MOTION SPEC (Framer Motion) — elegant, performant on any device
- Section reveals: fade + 24px rise on scroll (IntersectionObserver /
  whileInView), staggered children, threshold ~0.15, run once.
- Hero: subtle entrance timeline; floating badges loop (yoyo, ~4s ease).
- Cards: hover translateY(-6px) + soft shadow, spring transition.
- Animated counters for the stats when they enter the viewport.
- Respect `prefers-reduced-motion`: disable non-essential motion.
- Use transform/opacity only (GPU-friendly). No layout-thrash animations.
- Target 60fps; keep total JS light; lazy-load below-the-fold visuals.

# QUALITY BAR (this is the $10k part — do not skip)
- Fully responsive: 360px → 1440px+. Test RTL and LTR at every breakpoint.
- Lighthouse ≥ 90 for Performance, Accessibility, Best Practices, SEO.
- Accessibility: semantic HTML, focus states, aria labels, alt text, color
  contrast ≥ 4.5:1, keyboard-navigable menu/tabs/accordion.
- SEO: proper <title>, meta description, Open Graph tags, favicon, per-locale
  metadata, sitemap.xml, robots.txt.
- Performance: next/image for all images, font-display swap, code-split,
  no CLS, no blocking resources.
- Clean, typed, commented, reusable components. No dead code.

# DELIVERABLES
- A runnable Next.js project (npm install && npm run dev works first try).
- README with setup steps and where to edit placeholders.
- All 13 sections implemented, bilingual, animated, responsive.

# HOW TO PROCEED
First, restate your plan and the file/folder structure in one short message.
Ask me only the blocking questions. Then build section by section, starting
with the design tokens + layout + i18n scaffolding, then the Hero.
```

---

## 3) شرح عربي — لماذا كل جزء موجود (لك أنت)

**ROLE (الدور):** نطلب من المساعد أن يتقمّص "مهندس واجهات + مصمّم محترف" وأن ينتج كوداً جاهزاً للإنتاج لا نموذجاً — هذه الجملة وحدها ترفع جودة المخرج كثيراً.

**PROJECT + CORE FEATURES:** لخّصنا فكرة NEXUS وخدماته الفعلية من برومتك، مع تحذير صريح «لا تخترع ميزات» حتى لا يضيف المساعد أشياء غير موجودة في تطبيقك.

**STACK (التقنية):** اخترنا Next.js + Tailwind + Framer Motion لأنها المعيار الحالي لمواقع بهذا المستوى، وطلبنا **next-intl** لدعم عربي/إنجليزي مع تبديل `dir` تلقائياً — هذا جوهر طلبك (ثنائي اللغة). لا يحتاج backend؛ نموذج التواصل يُربط لاحقاً بخدمة مثل Formspree.

**DESIGN SYSTEM (نظام التصميم):** حوّلنا ألوان تطبيقك إلى "tokens" (متغيرات CSS) ليكون الموقع مطابقاً لهوية التطبيق تماماً، مع تحديد الحواف والظلال والمسافات بأسلوب iOS. هذا ما يمنع المخرج من أن يبدو "قالباً عاماً".

**TYPOGRAPHY (الخطوط):** حدّدنا خطاً عربياً (Tajawal) وخطاً لاتينياً (Inter) مع مقياس مرن (clamp) — ضروري ليبدو النص أنيقاً في اللغتين.

**SITEMAP (الأقسام):** 13 قسماً مرتّبة لأعلى تحويل: Hero بمحاكاة آيفون، شبكة مميزات، قسم "لمن NEXUS" بتبويبات لجمهورك الثلاثة، ثم "نظرات أعمق" بواجهات محاكاة (محادثة الذكاء الاصطناعي، أشرطة الماكروز، برنامج الأسبوع) — هذه أقسام "الإبهار" التي تبرّر قيمة الـ $10k.

**MOTION SPEC (الحركات):** طلبنا حركات ظهور عند التمرير، عدّادات متحركة، وبطاقات ترتفع عند المرور — مع احترام `prefers-reduced-motion` واستخدام transform/opacity فقط، حتى تعمل بسلاسة على أي جهاز (طلبك الحرفي: "elegant animations that load well on any device").

**QUALITY BAR (معيار الجودة):** هذا هو الفرق بين موقع عادي وموقع بـ $10k — تجاوب كامل، Lighthouse 90+، وصول (a11y)، وSEO كامل. من دون هذا القسم يعطيك أي مساعد نتيجة متوسطة.

**HOW TO PROCEED:** طلبنا منه أن يعرض خطته أولاً ويسأل الأسئلة الحاسمة فقط، ثم يبني قسماً قسماً بدءاً من نظام التصميم والـ i18n — لتتحكم أنت في المسار ولا يبني كل شيء دفعة واحدة.

---

### نصائح لاستخدام البرومت مع Cursor/Claude
- الصق البرومت كاملاً كأول رسالة، ثم اكتب: «ابدأ التنفيذ حسب الخطة».
- بعد بناء كل قسم اطلب لقطة/معاينة، وصحّح النصوص العربية إن لزم.
- عند اكتماله اطلب: «شغّل Lighthouse وحسّن أي بند أقل من 90».
- استبدل القيم المؤقتة (روابط المتجر، واتساب، البريد، الأسعار) في النهاية.

> جاهز أيضاً: أقدر أبني لك المشروع فعلياً بهذا البرومت (Next.js كامل) بدل تسليمه لأداة أخرى — قل لي وأبدأ.
