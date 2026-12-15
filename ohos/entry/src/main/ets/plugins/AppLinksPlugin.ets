// SPDX-License-Identifier: GPL-3.0-or-later

import {
  Any,
  EventChannel,
  EventSink,
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  StreamHandler,
} from '@ohos/flutter_ohos';
import { Want } from '@kit.AbilityKit';

export default class AppLinksPlugin implements FlutterPlugin, MethodCallHandler, StreamHandler {
  private methodChannel: MethodChannel | null = null;
  private eventChannel: EventChannel | null = null;
  private eventSink: EventSink | null = null;
  private initialLink: string | null = null;
  private latestLink: string | null = null;

  getUniqueClassName(): string {
    return 'AppLinksPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.methodChannel = new MethodChannel(
      binding.getBinaryMessenger(),
      'com.llfbandit.app_links/messages',
    );
    this.methodChannel.setMethodCallHandler(this);

    this.eventChannel = new EventChannel(
      binding.getBinaryMessenger(),
      'com.llfbandit.app_links/events',
    );
    this.eventChannel.setStreamHandler(this);
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.methodChannel?.setMethodCallHandler(null);
    this.methodChannel = null;
    this.eventChannel = null;
    this.eventSink = null;
  }

  onListen(_args: Any, events: EventSink): void {
    this.eventSink = events;
  }

  onCancel(_args: Any): void {
    this.eventSink = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'getInitialLink': {
        const link = this.initialLink;
        this.initialLink = null;
        result.success(link);
        break;
      }
      case 'getLatestLink':
        result.success(this.latestLink);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  handleWant(want: Want | undefined, isInitial: boolean): void {
    if (!want || !want.uri) {
      return;
    }
    const uri = want.uri.trim();
    if (!uri.toLowerCase().startsWith('readeck://')) {
      return;
    }
    this.latestLink = uri;
    if (isInitial) {
      this.initialLink = uri;
    }
    if (this.eventSink !== null) {
      this.eventSink.success(uri);
    }
  }
}
