/// 文件选择/保存结果的本地路径口径。
///
/// file_picker 13.x 把 `saveFile` 的返回值从字符串改成 `Uri?`（scheme 可能是
/// `file`、`content` 等），而 App 内既有调用方（导出回调、客户端工具回执）仍按
/// 「本地路径字符串」使用它。这里集中换算一次，避免首页导出与客户端工具各自解释
/// 一遍 Uri 而逐渐分叉。
library;

/// 把保存/选择结果 URI 换算成可展示、可复用的路径文本：`file` 方案取本地路径，
/// 其他方案（例如 Android 的 content URI）保留 URI 文本本身。
String pickedFileUriToPath(Uri uri) =>
    uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
