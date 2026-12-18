# تطبيق الرسائل والصوت

مشروع Flutter الأصلي موجود في هذا المجلد. يرسل العميل الرسائل النصية لصاحب العمل عبر WebSocket، ويستقبل صاحب العمل الرسائل والصوت الذي ولّده خادم XTTS من العينة المحفوظة على الخادم. يتضمن التطبيق شاشات العملاء والتقارير، ويستخدم `flutter_tts` محليًا عند تعذر توليد الصوت المستنسخ.

## تشغيل Flutter

من داخل مجلد `Hello-World`:

```bash
flutter pub get
flutter run
```

العنوان الافتراضي `ws://10.0.2.2:8080` مناسب لمحاكي Android عند تشغيل الخادم محليًا. للنشر، مرّر نطاق خدمة relay:

```bash
flutter run --dart-define=VOICE_SERVER_WS_URL=wss://YOUR-RELAY-DOMAIN
# أو
flutter build apk --dart-define=VOICE_SERVER_WS_URL=wss://YOUR-RELAY-DOMAIN
```

يتصل التطبيق بعنوان WebSocket، ويستنتج منه تلقائيًا عنوان HTTPS `https://YOUR-RELAY-DOMAIN/api/tts/voice-profile`.

## إعداد صوت صاحب العمل

1. انشر خدمتي `relay` و`tts` من مستودع [my-voice-server](https://github.com/abdalluhamohamed1-gif/my-voice-server)، مع Volume دائم مركب في خدمة `tts` على `/data`.
2. في إعدادات Railway لخدمة `relay`، اضبط يدويًا `VOICE_PROFILE_UPLOAD_TOKEN` إلى رمز قوي. أدخل الرمز نفسه في حقل رمز المالك في التطبيق؛ لا تحفظه في GitHub أو الكود.
3. افتح دور صاحب العمل، ثم **إعداد الصوت**. تحقق من رابط `voice-profile`، أدخل الرمز، واختر تسجيل WAV واضحًا. اضغط حفظ لرفع العينة مرة واحدة إلى الخادم.
4. بعد تأكيد حفظ العينة، فعّل **التحدث بصوتي المستنسخ**. عند وصول رسالة العميل، يولد الخادم ملف WAV باستخدام العينة المحفوظة ويرسله للمالك عبر WebSocket.
5. عند خطأ الخدمة أو تأخر التوليد، ينطق التطبيق الرسالة باستخدام `flutter_tts` كخيار احتياطي.

يمكن اختيار عينة جديدة لاحقًا لاستبدال العينة المخزنة. تبقى العينة على الخادم في Railway Volume بعد إعادة النشر، لكن حذف الـVolume يمحوها. لا تُرفع العينة إلى GitHub. استخدم تسجيلك أو تسجيلًا لديك إذن صريح باستخدامه.

## الخدمات الخلفية

إعداد Railway وDocker وتعليمات تشغيل XTTS موجودة في مستودع [my-voice-server](https://github.com/abdalluhamohamed1-gif/my-voice-server). يجب نشر الخادم وضبط رمز رفع العينة وإنشاء نطاق عام لـ`relay` فقط. يتطلب الاتصال إذن INTERNET المضاف إلى AndroidManifest.
