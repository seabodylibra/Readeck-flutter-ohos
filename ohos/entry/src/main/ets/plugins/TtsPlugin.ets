// SPDX-License-Identifier: GPL-3.0-or-later

import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';

export default class TtsPlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private activeEngineLang: string = '';
  private language: string = 'zh-CN';
  private speechRate: number = 0.5;
  private volume: number = 1.0;
  private pitch: number = 1.0;
  private requestCounter: number = 0;
  private activeRequestId: string = '';
  private stopped: boolean = false;

  getUniqueClassName(): string {
    return 'TtsPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(binding.getBinaryMessenger(), 'flutter_tts');
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.shutdownEngine();
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'setSharedInstance':
      case 'awaitSpeakCompletion':
      case 'setAudioAttributesForNavigation':
        result.success(1);
        break;
      case 'setLanguage': {
        const lang = typeof call.args === 'string' ? call.args : 'zh-CN';
        this.language = this.normalizeLanguage(lang);
        result.success(1);
        break;
      }
      case 'setSpeechRate': {
        const rate = Number(call.args);
        if (!Number.isNaN(rate)) {
          this.speechRate = Math.max(0.2, Math.min(1.0, rate));
        }
        result.success(1);
        break;
      }
      case 'setVolume': {
        const vol = Number(call.args);
        if (!Number.isNaN(vol)) {
          this.volume = Math.max(0.0, Math.min(1.0, vol));
        }
        result.success(1);
        break;
      }
      case 'setPitch': {
        const p = Number(call.args);
        if (!Number.isNaN(p)) {
          this.pitch = Math.max(0.5, Math.min(2.0, p));
        }
        result.success(1);
        break;
      }
      case 'getEngines':
        result.success(['ohos.CoreSpeechKit']);
        break;
      case 'getLanguages':
        result.success(['zh-CN', 'en-US']);
        break;
      case 'getVoices':
        this.handleGetVoices(result);
        break;
      case 'speak': {
        const text = this.extractSpeakText(call.args);
        if (!text || text.trim().length === 0) {
          result.success(0);
          return;
        }
        this.handleSpeak(text, result);
        break;
      }
      case 'pause':
      case 'stop': {
        this.stopCurrent();
        result.success(1);
        break;
      }
      default:
        result.notImplemented();
        break;
    }
  }

  private normalizeLanguage(raw: string): string {
    const lower = raw.trim().toLowerCase().replace('_', '-');
    if (lower.startsWith('en')) {
      return 'en-US';
    }
    return 'zh-CN';
  }

  private extractSpeakText(args: Object | null | undefined): string {
    if (typeof args === 'string') {
      return args;
    }
    if (args instanceof Map) {
      const val = args.get('text') as Object | undefined;
      return typeof val === 'string' ? val : '';
    }
    return '';
  }

  private async ensureEngine(targetLang: string): Promise<textToSpeech.TextToSpeechEngine> {
    if (this.engine !== null && this.activeEngineLang === targetLang) {
      return this.engine;
    }
    this.shutdownEngine();

    const preferredPerson: number = targetLang === 'en-US' ? 8 : 0;
    try {
      const engine = await this.createEngineFor(targetLang, preferredPerson);
      this.engine = engine;
      this.activeEngineLang = targetLang;
      this.attachListener(engine);
      return engine;
    } catch (_firstErr) {
      if (targetLang !== 'zh-CN') {
        const fallbackEngine = await this.createEngineFor('zh-CN', 0);
        this.engine = fallbackEngine;
        this.activeEngineLang = 'zh-CN';
        this.attachListener(fallbackEngine);
        return fallbackEngine;
      }
      throw new Error('CoreSpeechKit TTS engine unavailable');
    }
  }

  private createEngineFor(lang: string, person: number): Promise<textToSpeech.TextToSpeechEngine> {
    const extraParams: Record<string, Object> = {
      'style': 'interaction-broadcast',
      'locate': 'CN',
      'name': 'ReadeckTtsEngine',
    };
    const initParams: textToSpeech.CreateEngineParams = {
      language: lang,
      person: person,
      online: 1,
      extraParams: extraParams,
    };
    return textToSpeech.createEngine(initParams);
  }

  private attachListener(engine: textToSpeech.TextToSpeechEngine): void {
    const listener: textToSpeech.SpeakListener = {
      onStart: (requestId: string, _response: textToSpeech.StartResponse) => {
        if (!this.stopped && requestId === this.activeRequestId) {
          this.channel?.invokeMethod('speak.onStart', null);
        }
      },
      onComplete: (requestId: string, response: textToSpeech.CompleteResponse) => {
        if (!this.stopped && requestId === this.activeRequestId && response.type === 1) {
          this.activeRequestId = '';
          this.channel?.invokeMethod('speak.onComplete', null);
        }
      },
      onStop: (requestId: string, _response: textToSpeech.StopResponse) => {
        if (requestId === this.activeRequestId) {
          this.activeRequestId = '';
        }
        this.channel?.invokeMethod('speak.onCancel', null);
      },
      onError: (requestId: string, errorCode: number, errorMessage: string) => {
        if (!this.stopped && requestId === this.activeRequestId) {
          this.activeRequestId = '';
          this.channel?.invokeMethod('speak.onError', `${errorCode}: ${errorMessage}`);
        }
      },
    };
    engine.setListener(listener);
  }

  private handleSpeak(text: string, result: MethodResult): void {
    this.ensureEngine(this.language).then((engine: textToSpeech.TextToSpeechEngine) => {
      try {
        if (engine.isBusy()) {
          this.stopped = true;
          this.activeRequestId = '';
          engine.stop();
        }
      } catch (_e) {
        // Ignore stop failure if idle.
      }
      this.requestCounter += 1;
      const reqId = `readeck${this.requestCounter}`;
      this.stopped = false;
      this.activeRequestId = reqId;
      // Flutter speechRate 0.5 == 1.0x normal; CoreSpeechKit speed 0.5..2.0 (normal 1.0).
      const speed = Math.max(0.5, Math.min(2.0, this.speechRate * 2.0));
      const vol = Math.max(0, Math.min(2, Math.round(this.volume * 2)));
      const extraParams: Record<string, Object> = {
        'queueMode': 0,
        'speed': speed,
        'volume': vol,
        'pitch': this.pitch,
        'languageContext': this.activeEngineLang,
        'audioType': 'pcm',
        'playType': 1,
      };
      const speakParams: textToSpeech.SpeakParams = {
        requestId: reqId,
        extraParams: extraParams,
      };
      engine.speak(text, speakParams);
      result.success(1);
    }).catch((err: BusinessError | Error) => {
      const msg = (err as Error).message ?? 'TTS speak failed';
      this.channel?.invokeMethod('speak.onError', msg);
      result.success(0);
    });
  }

  private handleGetVoices(result: MethodResult): void {
    this.ensureEngine(this.language).then((engine: textToSpeech.TextToSpeechEngine) => {
      this.requestCounter += 1;
      const query: textToSpeech.VoiceQuery = {
        requestId: `voices${this.requestCounter}`,
        online: 1,
      };
      return engine.listVoices(query);
    }).then((voices: Array<textToSpeech.VoiceInfo>) => {
      const mapped: Array<Map<string, string>> = [];
      for (const voice of voices) {
        const entry: Map<string, string> = new Map();
        entry.set('name', `${voice.language}-${voice.person}`);
        entry.set('locale', voice.language);
        mapped.push(entry);
      }
      result.success(mapped);
    }).catch((_err: BusinessError | Error) => {
      result.success([]);
    });
  }

  private stopCurrent(): void {
    this.stopped = true;
    this.activeRequestId = '';
    if (this.engine !== null) {
      try {
        this.engine.stop();
      } catch (_e) {
        // Ignore stop errors when engine is idle.
      }
    }
  }

  private shutdownEngine(): void {
    this.stopped = true;
    this.activeRequestId = '';
    if (this.engine !== null) {
      try {
        this.engine.stop();
      } catch (_e) {
        // Ignore stop errors during shutdown.
      }
      try {
        this.engine.shutdown();
      } catch (_e) {
        // Ignore shutdown errors.
      }
      this.engine = null;
      this.activeEngineLang = '';
    }
  }
}
