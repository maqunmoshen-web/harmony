import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate<string>('filesDir', this.context.filesDir);
    AppStorage.setOrCreate<boolean>('appActive', true);
  }

  onForeground(): void {
    AppStorage.setOrCreate<boolean>('appActive', true);
  }

  onBackground(): void {
    AppStorage.setOrCreate<boolean>('appActive', false);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        return;
      }
      try {
        const mainWindow = windowStage.getMainWindowSync();
        mainWindow.setWindowSystemBarProperties({
          statusBarContentColor: '#24261F',
          navigationBarContentColor: '#24261F'
        });
      } catch (error) {
        // Window style is cosmetic; keep the app usable if the platform rejects it.
      }
    });
  }
}
