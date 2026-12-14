import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    excludeAppSupportFromBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  /// 가계부 DB가 들어 있는 Application Support 폴더를 iCloud·컴퓨터 백업에서 뺀다.
  /// 기기를 옮길 때는 앱 안의 '백업 파일 만들기'(비밀번호로 잠근 파일)를 쓴다.
  private func excludeAppSupportFromBackup() {
    let fileManager = FileManager.default
    guard var url = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return
    }
    do {
      try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
    } catch {
      NSLog("YenMate: Application Support를 백업에서 빼지 못했어요: \(error)")
    }
  }
}
