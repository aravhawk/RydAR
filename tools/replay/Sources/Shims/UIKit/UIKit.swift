public class UIApplication {
    public static let shared = UIApplication()
    public var isIdleTimerDisabled = false
    public enum State { case active, inactive, background }
    public var applicationState = State.active
}

public class UIDevice {
    public static let current = UIDevice()
    public enum Idiom { case phone, pad, unspecified }
    public var userInterfaceIdiom = Idiom.phone
}
