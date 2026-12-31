import Testing

@testable import StreamCore

struct CameraCategoryTests {
    @Test(arguments: ["TR | ŞEHİR KAMERALARI", "Şehir Kameraları", "Canlı Kamera", "CITY CAM", "Live Cameras", "Webcam"])
    func findsCameras(name: String) {
        #expect(MediaCategory(id: "1", name: name).isForCameras)
    }

    @Test(arguments: ["Gizli Kamera", "Kamera Arkası", "Live Cam", "XXX Webcam", "Mobese Kameraları", "Çam Sakızı", "Spor", "Camera +18"])
    func leavesOutOthers(name: String) {
        #expect(!MediaCategory(id: "1", name: name).isForCameras)
    }
}
