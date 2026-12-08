# AVIRA native media bridge is accessed through React Native's registered module APIs.
# Keep generated JNI and native bridge classes available to release builds.
-keep class com.avira.mediacore.** { *; }
