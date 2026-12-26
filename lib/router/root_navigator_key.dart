/// 根 Navigator 的全局 key，独立成文件以免弹窗、提示等底层组件反向依赖路由表。
library;

import 'package:flutter/widgets.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();
