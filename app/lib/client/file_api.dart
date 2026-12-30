// 机器人目录内的文件图片：字节经 GET 路由按路径回取，读取与增删改走 state/file_ops.dart（路径限定由服务端校验）

/// `fs/delete` 的撤销凭证：撤销窗内凭 token 原路恢复
typedef TrashTicket = ({String token, String path});

String fileUrl(String path) => '/api/agents/fs/file?path=${Uri.encodeQueryComponent(path)}';
