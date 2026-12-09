# Android App Icons

The Android app needs icon files in the following locations:

```
app/src/main/res/
  mipmap-mdpi/
    ic_launcher.png (48x48)
    ic_launcher_round.png (48x48)
  mipmap-hdpi/
    ic_launcher.png (72x72)
    ic_launcher_round.png (72x72)
  mipmap-xhdpi/
    ic_launcher.png (96x96)
    ic_launcher_round.png (96x96)
  mipmap-xxhdpi/
    ic_launcher.png (144x144)
    ic_launcher_round.png (144x144)
  mipmap-xxxhdpi/
    ic_launcher.png (192x192)
    ic_launcher_round.png (192x192)
```

## Quick Fix for Building

If you get errors about missing launcher icons during build, you can:

1. **Use Android Studio's Asset Studio:**
   - Open project in Android Studio
   - Right-click `res` folder
   - New > Image Asset
   - Select icon type "Launcher Icons"
   - Choose a source (image, clipart, or text)
   - Generate all sizes automatically

2. **Or use a simple placeholder:**
   Create a simple icon online at https://romannurik.github.io/AndroidAssetStudio/
   
3. **Or add this to your build.gradle temporarily:**
   ```gradle
   android {
       lint {
           checkReleaseBuilds false
           abortOnError false
       }
   }
   ```

## Alternative: Use ic_launcher_foreground

You can also just use the default Material icons by adding:

`app/src/main/res/drawable/ic_launcher_foreground.xml`

Then reference it in the manifest as `@drawable/ic_launcher_foreground`
