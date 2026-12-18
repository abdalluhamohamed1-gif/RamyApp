# تطبيق الرسائل والصوت

مشروع Flutter الأصلي موجود في هذا المجلد (`Hello-World`). يحتوي التطبيق على عميل يرسل رسائل نصية لصاحب العمل عبر WebSocket، وشاشة لصاحب العمل للعملاء والتقارير، وخيار نطق الرسائل بصوت عربي محلي أو بعينة صوت مرجعية من XTTS-v2.

## تشغيل Flutter

من داخل مجلد `Hello-World`:

```bash
flutter pub get
flutter run
```

العنوان الافتراضي `ws://10.0.2.2:8080` مناسب لمحاكي Android عند تشغيل الخادم محليًا. للنشر على Railway، أنشئ نطاقًا عامًا لخدمة `relay`، ثم شغّل/ابنِ التطبيق مع عنوان WebSocket الآمن:

```bash
flutter run --dart-define=VOICE_SERVER_WS_URL=wss://YOUR-RELAY-DOMAIN
# أو
flutter build apk --dart-define=VOICE_SERVER_WS_URL=wss://YOUR-RELAY-DOMAIN
```

من عنوان WebSocket نفسه يستنتج التطبيق عنوان API الافتراضي `https://YOUR-RELAY-DOMAIN/api/tts/synthesize`، ويمكن تعديله من إعداد الصوت داخل التطبيق.

## تفعيل صوتك المستنسخ

1. شغّل خدمتي `relay` و`tts` من مستودع [my-voice-server](https://github.com/abdalluhamohamed1-gif/my-voice-server) على Railway.
2. افتح دور **صاحب العمل**، واضغط **إعداد الصوت**، وتأكد من رابط API الذي ينتهي بـ`/api/tts/synthesize`.
3. اختر ملف WAV واضحًا لصوتك، واحفظ الإعداد، ثم فعّل **التحدث بصوتي المستنسخ**.
4. تصل رسالة العميل إلى شاشة صاحب العمل وينطقها XTTS بصوت العينة. إذا تعذر اتصال الصوت، يرجع التطبيق إلى `flutter_tts` المحلي.

اختيار ملف WAV يبقى في ذاكرة التطبيق لهذه الجلسة، لذلك أعد اختياره بعد إغلاق التطبيق بالكامل. لا تضع العينة في GitHub؛ تُرسل إلى الخادم عند التوليد. لا تستخدم إلا تسجيلك أو تسجيلًا لديك إذن صريح باستخدامه.

## الخدمات الخلفية

إعداد Railway وDocker وتعليمات تشغيل XTTS موجودة في مستودع [my-voice-server](https://github.com/abdalluhamohamed1-gif/my-voice-server). يجب أن يكون الخادم منشورًا قبل اختبار الصوت المستنسخ. WebSocket وخدمة الصوت يتطلبان وصولًا للشبكة، ويتطلب التشغيل المتصل إذن INTERNET المضاف إلى AndroidManifest.
