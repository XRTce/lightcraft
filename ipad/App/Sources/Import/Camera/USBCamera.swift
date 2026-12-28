import ImageCaptureCore

/// Cameras and phones on the USB port that do not show up as a drive.
final class USBCameraFinder: NSObject, CameraFinder {
    private let browser = ICDeviceBrowser()
    private var cameras: [ObjectIdentifier: USBCamera] = [:]
    private var found: ((any Camera) -> Void)?
    private var lost: ((any Camera) -> Void)?

    func start(_ found: @escaping (any Camera) -> Void, _ lost: @escaping (any Camera) -> Void) async -> Bool {
        (self.found, self.lost) = (found, lost)
        var status = browser.contentsAuthorizationStatus
        if status == .notDetermined { status = await browser.requestContentsAuthorization() }
        guard status == .authorized else { return false }
        browser.delegate = self
        browser.start()
        return true
    }

    func stop() {
        browser.stop()
        (found, lost) = (nil, nil)
    }

    private func add(_ device: ICCameraDevice) {
        let camera = USBCamera(device)
        cameras[ObjectIdentifier(device)] = camera
        found?(camera)
    }

    private func remove(_ device: ObjectIdentifier) {
        guard let camera = cameras.removeValue(forKey: device) else { return }
        // (first, so a download that fails now is known to have lost its camera)
        lost?(camera)
        camera.disconnected()
    }
}

extension USBCameraFinder: ICDeviceBrowserDelegate {
    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        nonisolated(unsafe) let device = device
        onMain { if let camera = device as? ICCameraDevice { self.add(camera) } }
    }

    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        let id = ObjectIdentifier(device)
        onMain { self.remove(id) }
    }
}

/// The framework does not promise which thread it calls on.
private nonisolated func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
    DispatchQueue.main.async { MainActor.assumeIsolated(work) }
}

final class USBCamera: NSObject, Camera {
    private let device: ICCameraDevice
    private var items: [ICCameraFile] = []
    private var opening: CheckedContinuation<Void, any Error>?
    private var downloading: CheckedContinuation<Void, any Error>?

    init(_ device: ICCameraDevice) {
        self.device = device
        super.init()
        device.delegate = self
    }

    var name: String { device.name ?? String(localized: "Camera") }

    func open() async throws -> [CameraFile] {
        try await withCheckedThrowingContinuation { done in
            opening = done
            device.requestOpenSession()
        }
        items = (device.mediaFiles ?? []).compactMap { $0 as? ICCameraFile }
        return items.enumerated().map { index, item in
            CameraFile(
                id: index, name: item.name ?? "\(index)", folder: item.parentFolder?.name ?? "", bytes: UInt64(max(item.fileSize, 0)),
                taken: item.exifCreationDate ?? item.creationDate)
        }
    }

    func thumbnail(_ file: CameraFile) async -> Data? {
        guard items.indices.contains(file.id) else { return nil }
        return await withCheckedContinuation { done in
            items[file.id].requestThumbnailData(options: [.imageSourceThumbnailMaxPixelSize: 320]) { @Sendable data, _ in done.resume(returning: data) }
        }
    }

    func download(_ file: CameraFile, into folder: URL) async throws {
        guard items.indices.contains(file.id) else { throw Problem(String(localized: "The camera no longer has it.")) }
        try await withCheckedThrowingContinuation { done in
            downloading = done
            let options: [ICDownloadOption: Any] = [.downloadsDirectoryURL: folder, .saveAsFilename: file.name, .overwrite: true]
            _ = items[file.id].requestDownload(options: options) { @Sendable [weak self] _, error in
                onMain { self?.downloaded(error) }
            }
        }
    }

    private func downloaded(_ error: (any Error)?) {
        if let error { downloading?.resume(throwing: error) } else { downloading?.resume() }
        downloading = nil
    }

    private func opened(_ error: (any Error)?) {
        if let error { opening?.resume(throwing: error) } else { opening?.resume() }
        opening = nil
    }

    /// Nothing more comes from it: end what waits.
    func disconnected() {
        let gone = Problem(String(localized: "The camera was disconnected."))
        opened(gone)
        downloaded(gone)
    }

    func close() { device.requestCloseSession() }
}

extension USBCamera: ICCameraDeviceDelegate {
    nonisolated func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {
        // (when it opened, the list of files is still to come)
        if let error { onMain { self.opened(error) } }
    }
    nonisolated func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) { onMain { self.opened(nil) } }
    nonisolated func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) {}
    nonisolated func didRemove(_ device: ICDevice) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: (any Error)?) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: (any Error)?) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
    nonisolated func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    nonisolated func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    nonisolated func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}
