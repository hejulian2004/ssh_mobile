# 应用级 R8 规则（与 flutter 工具自带规则叠加）。
# androidx.startup 的 InitializationProvider 通过 manifest meta-data 反射实例化
# 各库的 Initializer 实现；缺少保留规则会让进程在 provider 安装阶段直接崩溃。
-keep class androidx.startup.** { *; }
-keep class * implements androidx.startup.Initializer {
    <init>();
}

# Room 通过反射实例化编译期生成的 *_Impl 数据库类（WorkManager 的
# WorkDatabase 等经由 androidx.startup 在进程启动期创建）。
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
-dontwarn androidx.room.paging.**
