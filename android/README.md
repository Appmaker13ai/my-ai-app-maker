# APPORA AI Android wrapper

This Android app opens the existing APPORA Streamlit web app inside a WebView.
It requires an internet connection; the app and its online services remain hosted.

## Build
From this directory, run:

    gradle assembleDebug

The debug APK is created at:

    app/build/outputs/apk/debug/app-debug.apk

The GitHub Actions workflow also builds and uploads this APK as an artifact.
