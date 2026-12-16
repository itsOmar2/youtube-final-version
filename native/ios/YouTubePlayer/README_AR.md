# إضافة YouTubePlayer (تشغيل داخل التطبيق)

تعرض مشغّل YouTube الرسمي داخل التطبيق (WKWebView) بدون فتح المتصفح، مع أزرار:
**رجوع 5 ثواني · إيقاف/تشغيل · تقديم 5 ثواني · السرعة · شريط تقدم** وزر إغلاق.

## البناء (macOS فقط)
```bash
bash native/ios/YouTubePlayer/build_plugin.sh
```
ينتج `ios/plugins/YouTubePlayer.release.xcframework` و`.debug.xcframework` بجوار `YouTubePlayer.gdip`.
يجب أن يتطابق إصدار Godot (متغير `GODOT_TAG`، الافتراضي 4.3-stable) مع الإصدار الذي يصدّر المشروع.

## التفعيل
في `export_presets.cfg` يجب أن يكون `plugins/YouTubePlayer=true` (مفعّل في هذا المشروع)، ثم صدّر المشروع **Release**.
في Codemagic/GitHub استخدم ملفي `codemagic.yaml` / `.github/workflows/build-ipa.yml` فهما يبنيان الإضافة تلقائياً قبل التصدير.

## الملفات
- `youtube_player.cpp/.h`: ربط Godot (C++).
- `youtube_player_ios.mm/.h`: واجهة UIKit والمشغّل والأزرار.
