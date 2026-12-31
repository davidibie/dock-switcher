import Foundation

public enum InstallationPolicy {
    // A disk image's process keeps its backing volume busy. Do not allow an
    // installer/translocated copy to start the controller or register at login.
    public static func requiresInstallation(path: String, readOnly: Bool?) -> Bool {
        readOnly == true || path.split(separator: "/").contains("AppTranslocation") && path.hasPrefix("/private/var/folders/")
    }
    public static func requiresInstallation(bundle: URL) -> Bool {
        let readOnly = try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly
        return requiresInstallation(path: bundle.path, readOnly: readOnly)
    }
}
