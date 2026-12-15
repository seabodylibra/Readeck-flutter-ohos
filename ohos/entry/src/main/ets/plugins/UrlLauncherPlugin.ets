// SPDX-License-Identifier: GPL-3.0-or-later

import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';

export default class UrlLauncherPlugin implements FlutterPlugin, MethodCallHandler {
  private context: common.UIAbilityContext;
  private channel: MethodChannel | null = null;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'UrlLauncherPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'plugins.flutter.io/url_launcher');
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'canLaunch': {
        const url = call.argument('url') as string | null;
        result.success(this.isAllowedUrl(url));
        break;
      }
      case 'launch': {
        const url = call.argument('url') as string | null;
        if (!url || !this.isAllowedUrl(url)) {
          result.success(false);
          return;
        }
        const want: Want = {
          action: 'ohos.want.action.viewData',
          entities: ['entity.system.browsable'],
          uri: url,
        };
        this.context.startAbility(want).then(() => {
          result.success(true);
        }).catch((err: BusinessError) => {
          result.error('URL_LAUNCH_ERROR', `${err.code}: ${err.message}`, null);
        });
        break;
      }
      case 'closeWebView':
        result.success(null);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private isAllowedUrl(url: string | null): boolean {
    if (!url) {
      return false;
    }
    const lower = url.trim().toLowerCase();
    return lower.startsWith('https://') || lower.startsWith('http://') || lower.startsWith('mailto:');
  }
}
