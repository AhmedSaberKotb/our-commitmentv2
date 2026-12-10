# بناء Our Commitment Personal Life Planner APK

## قبل البدء

- افتح Repository الحالي على GitHub.
- فك ضغط الحزمة على جهازك.
- افتح المجلد الداخلي `our_commitment_flutter`.
- المطلوب رفع **محتويات** هذا المجلد إلى جذر Repository، بما فيها المجلد المخفي `.github`.

## رفع النسخة الجديدة

1. من صفحة Repository اختر `Add file` ثم `Upload files`.
2. اسحب محتويات `our_commitment_flutter` إلى منطقة الرفع.
3. عند وجود ملفات بالاسم نفسه، راجع أن الملفات الجديدة تستبدل القديمة، خصوصًا `pubspec.yaml` و`lib/` و`.github/workflows/build-apk.yml`.
4. اضغط `Commit changes` على فرع `main`.

## متابعة بناء APK

1. افتح تبويب `Actions`.
2. افتح أحدث تشغيل باسم `Build Our Commitment Personal Planner APK`.
3. راقب خطوات `flutter pub get` و`flutter test` و`flutter build apk --release`.
4. عند نجاح التشغيل، افتح صفحة الـRun نفسها وانزل إلى قسم `Artifacts`.
5. نزّل `our-commitment-personal-planner-apk.zip` وافك ضغطه.
6. الملف الناتج هو `app-release.apk`.

## تنبيه مهم حول بيانات النسخة القديمة

التطبيق الجديد يحتفظ بمعرّف Android السابق `com.example.our_commitment` ويحاول استيراد بيانات SharedPreferences القديمة إذا بقيت بيانات التطبيق عند التحديث. لكن APKs التي بُنيت على GitHub Actions سابقًا قد تكون استخدمت مفاتيح Debug مؤقتة مختلفة. لو Android رفض التثبيت كتحديث وطلب إزالة التطبيق القديم، لا تحذفه قبل التأكد أنك لا تحتاج بياناته؛ إزالة التطبيق تمسح بياناته المحلية. لا يوجد في النسخة القديمة مسار Backup/Restore مضمون.

## ملاحظات التنبيهات

- اسمح بإشعارات التطبيق من Android.
- توقيت التنبيهات مضبوط افتراضيًا على `Africa/Cairo`.
- التنبيهات الدقيقة اختيارية وقد تتطلب فتح إعداد خاص في Android. من دونها يستخدم التطبيق تنبيهات تقريبية قد تتأخر مع توفير البطارية.
- تنبيه وقت الفراغ الافتراضي كل 15 دقيقة، بحد أقصى 4 مرات لكل فترة فراغ. إعادة تنبيه المهمة غير المبدوءة تُحدد من داخل كل مهمة.

هذه حزمة مصدر مع Workflow لبناء APK؛ ليست ملف APK جاهزًا. يجب أن ينجح GitHub Actions ثم يتم اختبار APK على الهاتف.
