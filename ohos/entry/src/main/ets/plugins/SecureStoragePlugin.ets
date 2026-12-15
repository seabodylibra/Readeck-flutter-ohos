// SPDX-License-Identifier: GPL-3.0-or-later

import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';

const ALIAS_PREFIX: string = 'readeck.sec.';
const NAMESPACE_LABEL: string = 'org.readeck.flutter.secure';
const VERSION_PREFIX_BYTE: number = 0x01;

export default class SecureStoragePlugin implements FlutterPlugin, MethodCallHandler {
  private channel: MethodChannel | null = null;
  private encoder: util.TextEncoder = util.TextEncoder.create('utf-8');
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  getUniqueClassName(): string {
    return 'SecureStoragePlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.channel = new MethodChannel(
      binding.getBinaryMessenger(),
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    try {
      switch (call.method) {
        case 'write':
          this.handleWrite(call, result);
          break;
        case 'read':
          this.handleRead(call, result);
          break;
        case 'delete':
          this.handleDelete(call, result);
          break;
        case 'containsKey':
          this.handleContainsKey(call, result);
          break;
        case 'readAll':
          this.handleReadAll(result);
          break;
        case 'deleteAll':
          this.handleDeleteAll(result);
          break;
        case 'checkUpgradeStatus':
          result.success(null);
          break;
        default:
          result.notImplemented();
          break;
      }
    } catch (syncErr) {
      const err = syncErr as BusinessError;
      result.error('ASSET_SYNC_ERROR', `${err.code ?? ''}: ${err.message ?? syncErr}`, null);
    }
  }

  private encodeText(text: string): Uint8Array {
    return this.encoder.encodeInto(text);
  }

  private encodeSecret(value: string): Uint8Array {
    const raw = this.encodeText(value);
    const wrapped = new Uint8Array(raw.length + 1);
    wrapped[0] = VERSION_PREFIX_BYTE;
    wrapped.set(raw, 1);
    return wrapped;
  }

  private decodeSecret(bytes: Uint8Array): string {
    if (bytes.length > 0 && bytes[0] === VERSION_PREFIX_BYTE) {
      return this.decoder.decodeToString(bytes.subarray(1));
    }
    return this.decoder.decodeToString(bytes);
  }

  private aliasBytes(key: string): Uint8Array {
    return this.encodeText(ALIAS_PREFIX + key);
  }

  private handleWrite(call: MethodCall, result: MethodResult): void {
    const key = call.argument('key') as string | null;
    const value = call.argument('value') as string | null;
    if (!key) {
      result.error('INVALID_ARGUMENT', 'Missing key for secure storage write.', null);
      return;
    }
    if (value === null || value === undefined) {
      this.removeByKey(key).then(() => result.success(null)).catch((err: BusinessError) => {
        result.error('ASSET_DELETE_ERROR', `${err.code}: ${err.message}`, null);
      });
      return;
    }

    const attrs: asset.AssetMap = new Map();
    attrs.set(asset.Tag.ALIAS, this.aliasBytes(key));
    attrs.set(asset.Tag.SECRET, this.encodeSecret(value));
    attrs.set(asset.Tag.DATA_LABEL_NORMAL_1, this.encodeText(NAMESPACE_LABEL));
    attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);

    try {
      asset.add(attrs).then(() => {
        result.success(null);
      }).catch((err: BusinessError) => {
        result.error('ASSET_WRITE_ERROR', `${err.code}: ${err.message}`, null);
      });
    } catch (syncErr) {
      const err = syncErr as BusinessError;
      result.error('ASSET_WRITE_ERROR', `${err.code}: ${err.message}`, null);
    }
  }

  private handleRead(call: MethodCall, result: MethodResult): void {
    const key = call.argument('key') as string | null;
    if (!key) {
      result.success(null);
      return;
    }

    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.aliasBytes(key));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);

    try {
      asset.query(query).then((list: Array<asset.AssetMap>) => {
        if (list.length === 0) {
          result.success(null);
          return;
        }
        const secret = list[0].get(asset.Tag.SECRET) as Uint8Array | undefined;
        if (!secret) {
          result.success(null);
          return;
        }
        result.success(this.decodeSecret(secret));
      }).catch((err: BusinessError) => {
        if (err.code === asset.ErrorCode.NOT_FOUND) {
          result.success(null);
        } else {
          result.error('ASSET_READ_ERROR', `${err.code}: ${err.message}`, null);
        }
      });
    } catch (syncErr) {
      const err = syncErr as BusinessError;
      if (err.code === asset.ErrorCode.NOT_FOUND) {
        result.success(null);
      } else {
        result.error('ASSET_READ_ERROR', `${err.code}: ${err.message}`, null);
      }
    }
  }

  private handleDelete(call: MethodCall, result: MethodResult): void {
    const key = call.argument('key') as string | null;
    if (!key) {
      result.success(null);
      return;
    }

    this.removeByKey(key).then(() => {
      result.success(null);
    }).catch((err: BusinessError) => {
      result.error('ASSET_DELETE_ERROR', `${err.code}: ${err.message}`, null);
    });
  }

  private removeByKey(key: string): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.aliasBytes(key));
    try {
      return asset.remove(query).catch((err: BusinessError) => {
        if (err.code === asset.ErrorCode.NOT_FOUND) {
          return;
        }
        throw new Error(`${err.code}: ${err.message}`);
      });
    } catch (syncErr) {
      const err = syncErr as BusinessError;
      if (err.code === asset.ErrorCode.NOT_FOUND) {
        return Promise.resolve();
      }
      return Promise.reject(new Error(`${err.code}: ${err.message}`));
    }
  }

  private handleContainsKey(call: MethodCall, result: MethodResult): void {
    const key = call.argument('key') as string | null;
    if (!key) {
      result.success(false);
      return;
    }

    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.aliasBytes(key));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);

    try {
      asset.query(query).then((list: Array<asset.AssetMap>) => {
        result.success(list.length > 0);
      }).catch((err: BusinessError) => {
        if (err.code === asset.ErrorCode.NOT_FOUND) {
          result.success(false);
        } else {
          result.error('ASSET_CONTAINS_ERROR', `${err.code}: ${err.message}`, null);
        }
      });
    } catch (syncErr) {
      const err = syncErr as BusinessError;
      if (err.code === asset.ErrorCode.NOT_FOUND) {
        result.success(false);
      } else {
        result.error('ASSET_CONTAINS_ERROR', `${err.code}: ${err.message}`, null);
      }
    }
  }

  private handleReadAll(result: MethodResult): void {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.DATA_LABEL_NORMAL_1, this.encodeText(NAMESPACE_LABEL));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ATTRIBUTES);

    try {
      asset.query(query).then(async (list: Array<asset.AssetMap>) => {
        const output: Map<string, string> = new Map();
        for (const item of list) {
          const aliasBytes = item.get(asset.Tag.ALIAS) as Uint8Array | undefined;
          if (!aliasBytes) {
            continue;
          }
          const alias = this.decoder.decodeToString(aliasBytes);
          if (!alias.startsWith(ALIAS_PREFIX)) {
            continue;
          }
          const singleQuery: asset.AssetMap = new Map();
          singleQuery.set(asset.Tag.ALIAS, aliasBytes);
          singleQuery.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
          try {
            const singleRes = await asset.query(singleQuery);
            if (singleRes.length > 0) {
              const secret = singleRes[0].get(asset.Tag.SECRET) as Uint8Array | undefined;
              if (secret) {
                output.set(alias.substring(ALIAS_PREFIX.length), this.decodeSecret(secret));
              }
            }
          } catch (_e) {
            // Skip individual unreadable asset.
          }
        }
        result.success(output);
      }).catch((err: BusinessError) => {
        if (err.code === asset.ErrorCode.NOT_FOUND) {
          result.success(new Map<string, string>());
        } else {
          result.error('ASSET_READ_ALL_ERROR', `${err.code}: ${err.message}`, null);
        }
      });
    } catch (syncErr) {
      const err = syncErr as BusinessError;
      if (err.code === asset.ErrorCode.NOT_FOUND) {
        result.success(new Map<string, string>());
      } else {
        result.error('ASSET_READ_ALL_ERROR', `${err.code}: ${err.message}`, null);
      }
    }
  }

  private handleDeleteAll(result: MethodResult): void {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.DATA_LABEL_NORMAL_1, this.encodeText(NAMESPACE_LABEL));
    try {
      asset.remove(query).then(() => {
        result.success(null);
      }).catch((err: BusinessError) => {
        if (err.code === asset.ErrorCode.NOT_FOUND) {
          result.success(null);
        } else {
          result.error('ASSET_DELETE_ALL_ERROR', `${err.code}: ${err.message}`, null);
        }
      });
    } catch (syncErr) {
      const err = syncErr as BusinessError;
      if (err.code === asset.ErrorCode.NOT_FOUND) {
        result.success(null);
      } else {
        result.error('ASSET_DELETE_ALL_ERROR', `${err.code}: ${err.message}`, null);
      }
    }
  }
}
