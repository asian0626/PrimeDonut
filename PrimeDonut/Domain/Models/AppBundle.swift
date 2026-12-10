import Foundation

public enum AppBundle {
    public static var resources: Bundle {
        #if SWIFT_PACKAGE && !SWIFT_MODULE_RESOURCE_BUNDLE_UNAVAILABLE
        return Bundle.module
        #else
        return Bundle.main
        #endif
    }
}
