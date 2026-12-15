// SPDX-License-Identifier: GPL-3.0-or-later

import { FlutterAbility, FlutterEngine } from '@ohos/flutter_ohos';
import { AbilityConstant, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import PathProviderPlugin from '../plugins/PathProviderPlugin';
import SecureStoragePlugin from '../plugins/SecureStoragePlugin';
import UrlLauncherPlugin from '../plugins/UrlLauncherPlugin';
import AppLinksPlugin from '../plugins/AppLinksPlugin';
import TtsPlugin from '../plugins/TtsPlugin';
import SharePlugin from '../plugins/SharePlugin';

export default class EntryAbility extends FlutterAbility {
  private appLinksPlugin: AppLinksPlugin | null = null;
  private sharePlugin: SharePlugin | null = null;
  private initialWant: Want | undefined = undefined;

  configureFlutterEngine(flutterEngine: FlutterEngine): void {
    super.configureFlutterEngine(flutterEngine);
    this.appLinksPlugin = new AppLinksPlugin();
    this.sharePlugin = new SharePlugin(this.context);

    flutterEngine.getPlugins()?.add(new PathProviderPlugin(this.context));
    flutterEngine.getPlugins()?.add(new SecureStoragePlugin());
    flutterEngine.getPlugins()?.add(new UrlLauncherPlugin(this.context));
    flutterEngine.getPlugins()?.add(this.appLinksPlugin);
    flutterEngine.getPlugins()?.add(new TtsPlugin());
    flutterEngine.getPlugins()?.add(this.sharePlugin);
    GeneratedPluginRegistrant.registerWith(flutterEngine);

    if (this.initialWant !== undefined) {
      this.appLinksPlugin.handleWant(this.initialWant, true);
      this.sharePlugin.handleWant(this.initialWant);
      this.initialWant = undefined;
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.initialWant = want;
    super.onCreate(want, launchParam);
    if (this.appLinksPlugin !== null && this.initialWant !== undefined) {
      this.appLinksPlugin.handleWant(this.initialWant, true);
      this.sharePlugin?.handleWant(this.initialWant);
      this.initialWant = undefined;
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    super.onWindowStageCreate(windowStage);
    windowStage.getMainWindow().then((mainWindow: window.Window) => {
      mainWindow.setWindowLayoutFullScreen(true).catch(() => {});
      mainWindow.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        navigationBarColor: '#00000000',
      }).catch(() => {});
    }).catch(() => {});
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onNewWant(want, launchParam);
    this.appLinksPlugin?.handleWant(want, false);
    this.sharePlugin?.handleWant(want);
  }
}
