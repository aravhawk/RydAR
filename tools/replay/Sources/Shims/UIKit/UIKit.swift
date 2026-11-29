public enum UIApplicationState { case active, inactive, background }

public class UIApplication {
    public static let shared = UIApplication()
    public var isIdleTimerDisabled = false
    public var applicationState: UIApplicationState = .active
}

public enum UIUserInterfaceIdiom { case unspecified, phone, pad }

public class UIDevice {
    public static let current = UIDevice()
    public var userInterfaceIdiom: UIUserInterfaceIdiom = .phone
}
