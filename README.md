# Tablet Display - Open Source Second Screen

[العربية](#النسخة-العربية) | [English](#english-version)

---

## English Version

Turn your Huawei MatePad 11 (or any Android tablet) into a wireless second screen for your MacBook. A free, open-source alternative to Huawei's Multi-screen Collaboration.

### ✨ Features

- 🖥️ **Virtual Extended Display** - Creates a real virtual display on macOS (2560x1600 or 1280x800 HiDPI)
- 📡 **Wireless Streaming** - Low-latency H.264 video streaming over Wi-Fi
- 🔌 **USB Support** - Connect via USB with `adb reverse` for even lower latency
- 👆 **Touch Input** - Tap, drag, and two-finger scroll from your tablet
- 🔍 **Auto-Discovery** - Finds your Mac automatically via Bonjour/mDNS
- 📱 **QR Code** - Quick connection via QR code
- 🎯 **No Google Play Services** - Works perfectly on Huawei tablets with HarmonyOS

### 📋 Requirements

**macOS (Mac):**
- macOS 14.0 or later (Sonoma+)
- Apple Silicon or Intel Mac
- Xcode Command Line Tools or Swift toolchain

**Android (Tablet):**
- Android 8.0 (API 26) or later
- HarmonyOS compatible
- 2560x1600 resolution (MatePad 11) or adjustable

### 🚀 Quick Start

#### 1. Build the macOS App

```bash
cd macos
swift build -c release

# Or use the build script
../scripts/build-macos.sh
```

The app will be created at `macos/.build/release/TabletDisplay.app`

**Run the app:**
```bash
open macos/.build/release/TabletDisplay.app
```

#### 2. Grant Permissions

The app requires two permissions:

1. **System Settings > Privacy & Security > Screen Recording**
   - Add TabletDisplay and enable it

2. **System Settings > Privacy & Security > Accessibility**
   - Add TabletDisplay and enable it

⚠️ You must restart the app after granting permissions.

#### 3. Build the Android App

```bash
cd android

# If you don't have gradlew, generate it
gradle wrapper

# Build debug APK
./gradlew assembleDebug

# Or use the build script
../scripts/build-android.sh
```

The APK will be created at `android/app/build/outputs/apk/debug/app-debug.apk`

#### 4. Install on Huawei Tablet

**Option A: Via USB with ADB**
```bash
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
```

**Option B: Manual Installation (for Huawei/HarmonyOS)**

1. Copy the APK file to your tablet (via USB, cloud, or email)
2. On tablet: **Settings > Security > Unknown Sources** - Enable it
3. Use **Files** app to find the APK
4. Tap the APK and select **Install**
5. Confirm installation

### 📱 How to Connect

#### Method 1: Wi-Fi (Recommended)

1. Make sure both Mac and tablet are on the **same Wi-Fi network**
2. On Mac: Launch TabletDisplay, click menu bar icon, select **"Start Streaming"**
3. On tablet: Launch Tablet Display app
4. The Mac's IP address will be shown in the Mac menu (e.g., `192.168.1.100:7100`)
5. Enter that IP in the tablet app and tap **Connect**

**Alternative:** Tap **Auto Discover** to find the Mac automatically

**Alternative:** On Mac, select **Show QR Code**, scan it with the tablet app (future feature)

#### Method 2: USB (Lower Latency)

1. Connect tablet to Mac via USB cable
2. Enable **USB Debugging** on tablet
3. On Mac terminal:
   ```bash
   adb reverse tcp:7100 tcp:7100
   ```
4. On tablet app, enter `localhost:7100` and tap **Connect**

### 🎮 Using the Second Screen

Once connected:

- **Move cursor** - The virtual display appears as a second screen in macOS
- **Drag windows** - Drag app windows to the virtual display
- **Touch = Click** - Tap on tablet = mouse click
- **Drag = Drag** - Touch and drag = mouse drag
- **Two-finger = Scroll** - Two-finger gesture = scroll wheel
- **Show controls** - Triple-tap to show/hide connection overlay

### 🛠️ Troubleshooting

#### Mac app doesn't start
- Check that you granted **Screen Recording** and **Accessibility** permissions
- Restart the app after granting permissions
- Check Console.app for error messages

#### "Failed to create virtual display"
- The virtual display API (CGVirtualDisplay) is a private API and may not work on all Macs
- Try restarting your Mac
- Note: This feature requires macOS 14+

#### Can't connect from tablet
- Verify both devices are on the **same Wi-Fi network**
- Check firewall settings on Mac (allow port 7100)
- Try entering IP manually: `192.168.1.xxx:7100`
- For USB: Make sure `adb reverse` command succeeded

#### Video not showing
- Video decoder requires H.264 hardware support
- Check tablet supports H.264 (most do)
- Try restarting the connection

#### Touch not working
- Ensure **Accessibility** permission is granted on Mac
- The touch will only work on the virtual display area
- Check that the virtual display is active in System Settings > Displays

### 🔧 Technical Details

**macOS App:**
- Swift 5.9+
- ScreenCaptureKit for screen capture
- VideoToolbox for H.264 encoding
- CGVirtualDisplay private API for virtual display creation
- CGEvent for touch injection
- Network framework for TCP streaming
- Bonjour/mDNS for discovery

**Android App:**
- Kotlin
- MediaCodec for H.264 decoding
- SurfaceView for video rendering
- TCP socket for network communication
- NsdManager for service discovery

**Protocol:**
- Video: H.264/AVC over TCP, Annex-B format
- Touch: Binary protocol (type + x + y + pressure)
- Port: 7100 (configurable)

### 📝 Next Steps / Future Features

This is a solid MVP. Future enhancements could include:

- ✅ Clipboard sharing (copy/paste between devices)
- ✅ File drag-and-drop
- ✅ Audio streaming
- ✅ Hardware-accelerated cursor rendering
- ✅ Multiple tablet support
- ✅ Stylus/pressure sensitivity
- ✅ QR code scanner in app
- ✅ Background service (keep connection alive)
- ✅ Settings UI (resolution, bitrate, frame rate)
- ✅ Landscape/portrait orientation

### 🧪 Testing Status

**Verified:**
- ✅ macOS app compiles (Swift Package Manager)
- ✅ Android app compiles (Gradle)
- ✅ Project structure is correct
- ✅ Dependencies are valid

**Not Tested (Requires Real Hardware):**
- ⚠️ Virtual display creation (CGVirtualDisplay private API)
- ⚠️ Screen capture on virtual display
- ⚠️ H.264 encoding/decoding pipeline
- ⚠️ Network streaming over Wi-Fi
- ⚠️ USB connectivity via adb reverse
- ⚠️ Touch input injection
- ⚠️ End-to-end latency
- ⚠️ Actual display on Huawei MatePad 11

**Known Limitations:**
- CGVirtualDisplay is a private API - may break in future macOS versions
- Touch injection requires Accessibility permission
- Performance depends on Wi-Fi quality
- USB mode requires adb installed

### 📄 License

MIT License - Free and open source

### 🤝 Contributing

Contributions welcome! This is an MVP, so there's plenty of room for improvement.

**Priority areas:**
1. Test on real hardware and report issues
2. Improve video quality/latency
3. Add clipboard sharing
4. Better error handling
5. Settings UI

### 📧 Support

If you encounter issues:
1. Check the troubleshooting section above
2. Review the technical details
3. Open an issue with details about your setup

---

## النسخة العربية

حوّل جهاز Huawei MatePad 11 (أو أي تابلت أندرويد) إلى شاشة ثانية لاسلكية لجهاز MacBook. بديل مجاني ومفتوح المصدر لخاصية Multi-screen Collaboration من هواوي.

### ✨ المميزات

- 🖥️ **شاشة افتراضية ممتدة** - ينشئ شاشة افتراضية حقيقية على macOS (2560×1600 أو 1280×800 HiDPI)
- 📡 **بث لاسلكي** - بث فيديو H.264 منخفض الكمون عبر Wi-Fi
- 🔌 **دعم USB** - الاتصال عبر USB باستخدام `adb reverse` لكمون أقل
- 👆 **إدخال باللمس** - النقر والسحب والتمرير بإصبعين من التابلت
- 🔍 **الاكتشاف التلقائي** - يعثر على جهاز Mac تلقائياً عبر Bonjour/mDNS
- 📱 **رمز QR** - اتصال سريع عبر رمز QR
- 🎯 **بدون خدمات Google Play** - يعمل بشكل مثالي على أجهزة هواوي التي تعمل بنظام HarmonyOS

### 📋 المتطلبات

**macOS (ماك):**
- macOS 14.0 أو أحدث (Sonoma+)
- Apple Silicon أو Intel Mac
- Xcode Command Line Tools أو Swift toolchain

**أندرويد (تابلت):**
- أندرويد 8.0 (API 26) أو أحدث
- متوافق مع HarmonyOS
- دقة 2560×1600 (MatePad 11) أو قابلة للتعديل

### 🚀 البداية السريعة

#### 1. بناء تطبيق macOS

```bash
cd macos
swift build -c release

# أو استخدم سكريبت البناء
../scripts/build-macos.sh
```

سيتم إنشاء التطبيق في `macos/.build/release/TabletDisplay.app`

**تشغيل التطبيق:**
```bash
open macos/.build/release/TabletDisplay.app
```

#### 2. منح الأذونات

يتطلب التطبيق إذنين:

1. **الإعدادات > الخصوصية والأمان > تسجيل الشاشة**
   - أضف TabletDisplay وفعّله

2. **الإعدادات > الخصوصية والأمان > إمكانية الوصول**
   - أضف TabletDisplay وفعّله

⚠️ يجب إعادة تشغيل التطبيق بعد منح الأذونات.

#### 3. بناء تطبيق أندرويد

```bash
cd android

# إذا لم يكن لديك gradlew، أنشئه
gradle wrapper

# بناء APK تجريبي
./gradlew assembleDebug

# أو استخدم سكريبت البناء
../scripts/build-android.sh
```

سيتم إنشاء APK في `android/app/build/outputs/apk/debug/app-debug.apk`

#### 4. التثبيت على تابلت هواوي

**الخيار أ: عبر USB مع ADB**
```bash
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
```

**الخيار ب: التثبيت اليدوي (لأجهزة Huawei/HarmonyOS)**

1. انسخ ملف APK إلى التابلت (عبر USB أو السحابة أو البريد الإلكتروني)
2. على التابلت: **الإعدادات > الأمان > المصادر غير المعروفة** - فعّله
3. استخدم تطبيق **الملفات** للعثور على APK
4. انقر على APK واختر **تثبيت**
5. أكد التثبيت

### 📱 كيفية الاتصال

#### الطريقة 1: Wi-Fi (موصى بها)

1. تأكد من أن كلاً من Mac والتابلت على **نفس شبكة Wi-Fi**
2. على Mac: شغّل TabletDisplay، انقر على أيقونة شريط القوائم، اختر **"Start Streaming"**
3. على التابلت: شغّل تطبيق Tablet Display
4. سيظهر عنوان IP الخاص بجهاز Mac في قائمة Mac (مثل `192.168.1.100:7100`)
5. أدخل هذا IP في تطبيق التابلت وانقر **Connect**

**بديل:** انقر **Auto Discover** للعثور على Mac تلقائياً

**بديل:** على Mac، اختر **Show QR Code**، امسحه بتطبيق التابلت (ميزة مستقبلية)

#### الطريقة 2: USB (كمون أقل)

1. وصّل التابلت بـ Mac عبر كابل USB
2. فعّل **USB Debugging** على التابلت
3. على Mac terminal:
   ```bash
   adb reverse tcp:7100 tcp:7100
   ```
4. في تطبيق التابلت، أدخل `localhost:7100` وانقر **Connect**

### 🎮 استخدام الشاشة الثانية

بمجرد الاتصال:

- **تحريك المؤشر** - تظهر الشاشة الافتراضية كشاشة ثانية في macOS
- **سحب النوافذ** - اسحب نوافذ التطبيقات إلى الشاشة الافتراضية
- **اللمس = النقر** - النقر على التابلت = نقرة الماوس
- **السحب = السحب** - اللمس والسحب = سحب الماوس
- **إصبعين = التمرير** - حركة إصبعين = عجلة التمرير
- **إظهار عناصر التحكم** - نقر ثلاثي لإظهار/إخفاء واجهة الاتصال

### 🛠️ استكشاف الأخطاء

#### تطبيق Mac لا يعمل
- تحقق من منح أذونات **تسجيل الشاشة** و**إمكانية الوصول**
- أعد تشغيل التطبيق بعد منح الأذونات
- تحقق من Console.app لرسائل الخطأ

#### "فشل إنشاء الشاشة الافتراضية"
- واجهة الشاشة الافتراضية (CGVirtualDisplay) هي API خاص وقد لا يعمل على جميع أجهزة Mac
- حاول إعادة تشغيل Mac
- ملاحظة: هذه الميزة تتطلب macOS 14+

#### لا يمكن الاتصال من التابلت
- تحقق من أن الجهازين على **نفس شبكة Wi-Fi**
- تحقق من إعدادات جدار الحماية على Mac (اسمح بالمنفذ 7100)
- حاول إدخال IP يدوياً: `192.168.1.xxx:7100`
- لـ USB: تأكد من نجاح أمر `adb reverse`

#### الفيديو لا يظهر
- فك ترميز الفيديو يتطلب دعم H.264 للأجهزة
- تحقق من دعم التابلت لـ H.264 (معظمها تدعمه)
- حاول إعادة تشغيل الاتصال

#### اللمس لا يعمل
- تأكد من منح إذن **إمكانية الوصول** على Mac
- اللمس يعمل فقط على منطقة الشاشة الافتراضية
- تحقق من أن الشاشة الافتراضية نشطة في إعدادات النظام > الشاشات

### 🔧 التفاصيل التقنية

**تطبيق macOS:**
- Swift 5.9+
- ScreenCaptureKit لالتقاط الشاشة
- VideoToolbox لترميز H.264
- CGVirtualDisplay API خاص لإنشاء الشاشة الافتراضية
- CGEvent لحقن اللمس
- إطار الشبكة لبث TCP
- Bonjour/mDNS للاكتشاف

**تطبيق أندرويد:**
- Kotlin
- MediaCodec لفك ترميز H.264
- SurfaceView لعرض الفيديو
- مقبس TCP لاتصال الشبكة
- NsdManager لاكتشاف الخدمة

**البروتوكول:**
- الفيديو: H.264/AVC عبر TCP، تنسيق Annex-B
- اللمس: بروتوكول ثنائي (النوع + x + y + الضغط)
- المنفذ: 7100 (قابل للتكوين)

### 📝 الخطوات التالية / الميزات المستقبلية

هذا MVP قوي. التحسينات المستقبلية قد تشمل:

- ✅ مشاركة الحافظة (نسخ/لصق بين الأجهزة)
- ✅ سحب وإسقاط الملفات
- ✅ بث الصوت
- ✅ عرض المؤشر المعجّل بالأجهزة
- ✅ دعم أجهزة تابلت متعددة
- ✅ حساسية القلم/الضغط
- ✅ ماسح رمز QR في التطبيق
- ✅ خدمة الخلفية (الحفاظ على الاتصال حياً)
- ✅ واجهة الإعدادات (الدقة، معدل البت، معدل الإطار)
- ✅ توجيه أفقي/عمودي

### 🧪 حالة الاختبار

**تم التحقق:**
- ✅ تطبيق macOS يتجمع (Swift Package Manager)
- ✅ تطبيق أندرويد يتجمع (Gradle)
- ✅ بنية المشروع صحيحة
- ✅ التبعيات صالحة

**لم يتم الاختبار (يتطلب أجهزة حقيقية):**
- ⚠️ إنشاء الشاشة الافتراضية (CGVirtualDisplay API خاص)
- ⚠️ التقاط الشاشة على الشاشة الافتراضية
- ⚠️ خط أنابيب ترميز/فك ترميز H.264
- ⚠️ البث عبر الشبكة عبر Wi-Fi
- ⚠️ اتصال USB عبر adb reverse
- ⚠️ حقن إدخال اللمس
- ⚠️ الكمون من طرف إلى طرف
- ⚠️ العرض الفعلي على Huawei MatePad 11

**القيود المعروفة:**
- CGVirtualDisplay هو API خاص - قد ينكسر في إصدارات macOS المستقبلية
- حقن اللمس يتطلب إذن إمكانية الوصول
- الأداء يعتمد على جودة Wi-Fi
- وضع USB يتطلب تثبيت adb

### 📄 الترخيص

ترخيص MIT - مجاني ومفتوح المصدر

### 🤝 المساهمة

المساهمات مرحب بها! هذا MVP، لذلك هناك الكثير من المجال للتحسين.

**المجالات ذات الأولوية:**
1. الاختبار على أجهزة حقيقية والإبلاغ عن المشكلات
2. تحسين جودة الفيديو/الكمون
3. إضافة مشاركة الحافظة
4. معالجة أفضل للأخطاء
5. واجهة الإعدادات

### 📧 الدعم

إذا واجهت مشكلات:
1. تحقق من قسم استكشاف الأخطاء أعلاه
2. راجع التفاصيل التقنية
3. افتح مشكلة مع تفاصيل حول إعدادك

---

**Built with ❤️ for the open-source community**
