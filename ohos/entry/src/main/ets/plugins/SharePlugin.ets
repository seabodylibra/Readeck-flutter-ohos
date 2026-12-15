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
import { common, Want } from '@kit.AbilityKit';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';

export default class SharePlugin implements FlutterPlugin, MethodCallHandler, StreamHandler {
  private context: common.UIAbilityContext;
  private methodChannel: MethodChannel | null = null;
  private eventChannel: EventChannel | null = null;
  private eventSink: EventSink | null = null;
  private pendingInitialShare: string | null = null;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'SharePlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.methodChannel = new MethodChannel(
      binding.getBinaryMessenger(),
      'org.readeck.flutter/share',
    );
    this.methodChannel.setMethodCallHandler(this);

    this.eventChannel = new EventChannel(
      binding.getBinaryMessenger(),
      'org.readeck.flutter/share_events',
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
    if (this.pendingInitialShare !== null) {
      const payload = this.pendingInitialShare;
      this.pendingInitialShare = null;
      this.eventSink.success(payload);
    }
  }

  onCancel(_args: Any): void {
    this.eventSink = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'getInitialSharedText': {
        const text = this.pendingInitialShare;
        this.pendingInitialShare = null;
        result.success(text);
        break;
      }
      case 'shareLink': {
        const url = call.argument('url') as string | null;
        const title = call.argument('title') as string | null;
        if (!url || url.trim().length === 0) {
          result.error('INVALID_ARGUMENT', 'Missing url to share.', null);
          return;
        }
        this.handleShareLink(url.trim(), title?.trim() ?? '', result);
        break;
      }
      default:
        result.notImplemented();
        break;
    }
  }

  handleWant(want: Want | undefined): void {
    if (!want) {
      return;
    }
    const action = want.action ?? '';
    if (action !== 'ohos.want.action.sendData' && action !== 'ohos.want.action.sendMultipleData') {
      return;
    }

    systemShare.getSharedData(want).then((sharedData: systemShare.SharedData) => {
      const records = sharedData.getRecords();
      for (const record of records) {
        const candidate = (record.content ?? record.uri ?? '').trim();
        if (candidate.length > 0) {
          const title = (record.title ?? '').trim();
          const combined = title.length > 0 && !candidate.includes(title)
            ? `${title}\n${candidate}`
            : candidate;
          this.dispatchSharedText(combined);
          return;
        }
      }
      this.extractFallbackFromWant(want);
    }).catch((_err: BusinessError) => {
      this.extractFallbackFromWant(want);
    });
  }

  private extractFallbackFromWant(want: Want): void {
    if (want.uri && want.uri.trim().length > 0) {
      this.dispatchSharedText(want.uri.trim());
      return;
    }
    const params = want.parameters;
    if (params) {
      const keys = ['ability.params.text', 'ohos.extra.param.key.contentText', 'url', 'text'];
      for (const key of keys) {
        const value = params[key];
        if (typeof value === 'string' && value.trim().length > 0) {
          this.dispatchSharedText(value.trim());
          return;
        }
      }
    }
  }

  private dispatchSharedText(payload: string): void {
    if (this.eventSink !== null) {
      this.eventSink.success(payload);
    } else {
      this.pendingInitialShare = payload;
    }
  }

  private handleShareLink(url: string, title: string, result: MethodResult): void {
    try {
      const isHttp = url.toLowerCase().startsWith('http://') || url.toLowerCase().startsWith('https://');
      const record: systemShare.SharedRecord = {
        utd: isHttp ? utd.UniformDataType.HYPERLINK : utd.UniformDataType.PLAIN_TEXT,
        content: url,
        title: title.length > 0 ? title : url,
      };
      const data = new systemShare.SharedData(record);
      const controller = new systemShare.ShareController(data);
      const options: systemShare.ShareControllerOptions = {
        selectionMode: systemShare.SelectionMode.SINGLE,
        previewMode: systemShare.SharePreviewMode.DEFAULT,
      };
      controller.show(this.context, options).then(() => {
        result.success(true);
      }).catch((err: BusinessError) => {
        result.error('SHARE_SHOW_ERROR', `${err.code}: ${err.message}`, null);
      });
    } catch (err) {
      result.error('SHARE_ERROR', (err as Error).message, null);
    }
  }
}
