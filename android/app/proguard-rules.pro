# WorkManager / Room подключаются через RuStore Push SDK.
# R8 в release-сборке не должен удалять сгенерированную Room-базу WorkManager.
-keep class androidx.work.** { *; }
-keep class * extends androidx.room.RoomDatabase { *; }
-keepclassmembers class * extends androidx.room.RoomDatabase {
    <init>();
}
-keep class androidx.room.RoomDatabase { *; }
-dontwarn androidx.work.**
