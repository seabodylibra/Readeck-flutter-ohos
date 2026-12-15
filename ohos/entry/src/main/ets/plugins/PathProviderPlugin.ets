// SPDX-License-Identifier: GPL-3.0-or-later

import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { common } from '@kit.AbilityKit';

export default class PathProviderPlugin implements FlutterPlugin, MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel | null = null;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'PathProviderPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'plugins.flutter.io/path_provider');
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    try {
      switch (call.method) {
        case 'getTemporaryDirectory':
          result.success(this.context.tempDir);
          break;
        case 'getApplicationSupportDirectory':
        case 'getApplicationDocumentsDirectory':
        case 'getStorageDirectory':
          result.success(this.context.filesDir);
          break;
        case 'getApplicationCacheDirectory':
          result.success(this.context.cacheDir);
          break;
        case 'getExternalCacheDirectories':
          result.success([this.context.cacheDir]);
          break;
        case 'getExternalStorageDirectories':
          result.success([this.context.filesDir]);
          break;
        default:
          result.notImplemented();
          break;
      }
    } catch (error) {
      result.error('OHOS_PATH_PROVIDER_ERROR', (error as Error).message, null);
    }
  }
}
