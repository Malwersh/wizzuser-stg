import Flutter
import UIKit
import GoogleMaps

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Register legacy notification plugins before UIApplication finishes launching.
  lazy var appFlutterEngine = FlutterEngine(name: "whizz.application")

  private var activityLinkChannel: FlutterMethodChannel?
  private var pendingActivityLink: String?

  fileprivate func receiveActivityLink(_ url: URL) -> Bool {
    guard url.scheme == "wizuser", url.host == "orders", url.pathComponents.count == 2,
          url.query == nil, url.fragment == nil else { return false }
    pendingActivityLink = url.absoluteString
    activityLinkChannel?.invokeMethod("openOrderTracking", arguments: url.absoluteString)
    return true
  }

  override func application(_ app: UIApplication, open url: URL,
      options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    if receiveActivityLink(url) { return true }
    return super.application(app, open: url, options: options)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Use a dedicated Google Maps SDK key (Maps SDK for iOS enabled) rather than
    // the Firebase API key in GoogleService-Info.plist. The Firebase key does not
    // have Maps SDK for iOS enabled, which caused blank/white map tiles.
    GMSServices.provideAPIKey("AIzaSyDrvzgil3g2SwE8zl_44IGM35n7khAyoVI")

    if let url = launchOptions?[.url] as? URL { _ = receiveActivityLink(url) }
    appFlutterEngine.run()
    configureFlutterEngine()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func configureFlutterEngine() {
    GeneratedPluginRegistrant.register(with: appFlutterEngine)
    let messenger = appFlutterEngine.binaryMessenger
    if #available(iOS 16.1, *) {
      LiveActivityChannel.shared.register(with: messenger)
    }
    let channel = FlutterMethodChannel(name: "com.wiz.wizuserapp/activity_link", binaryMessenger: messenger)
    activityLinkChannel = channel
    channel.setMethodCallHandler { [weak self] call, reply in
      if call.method == "pendingOrderLink" {
        reply(self?.pendingActivityLink)
        self?.pendingActivityLink = nil
      } else { reply(FlutterMethodNotImplemented) }
    }
  }
}

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
      options connectionOptions: UIScene.ConnectionOptions) {
    guard let windowScene = scene as? UIWindowScene,
          let app = UIApplication.shared.delegate as? AppDelegate else { return }
    let controller = FlutterViewController(engine: app.appFlutterEngine, nibName: nil, bundle: nil)
    let sceneWindow = UIWindow(windowScene: windowScene)
    sceneWindow.rootViewController = controller
    window = sceneWindow
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    sceneWindow.makeKeyAndVisible()
    if let app = UIApplication.shared.delegate as? AppDelegate {
      for context in connectionOptions.urlContexts { _ = app.receiveActivityLink(context.url) }
    }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let app = UIApplication.shared.delegate as? AppDelegate
    let remaining = URLContexts.filter { app?.receiveActivityLink($0.url) != true }
    if !remaining.isEmpty { super.scene(scene, openURLContexts: Set(remaining)) }
  }
}
