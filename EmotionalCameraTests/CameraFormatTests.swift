import Testing
@testable import EmotionalCamera

struct CameraFormatTests {
    typealias Format = CameraEngine.Format

    private func format(_ rates: ClosedRange<Double>, view: Float = 70, multi: Bool = true, width: Int32 = 1920) -> Format {
        Format(width: width, height: width * 9 / 16, sRGB: true, multiCam: multi, fieldOfView: view, rates: [rates])
    }

    @Test func prefersSixtyThenWidestView() {
        let formats = [format(1...30, view: 90), format(1...60), format(30...120, view: 80)]
        let choice = Format.best(in: formats, width: 1920, multiCam: false)
        #expect(choice?.index == 2)
        #expect(choice?.rate == 60)
    }

    @Test func fallsBackWithinSupportedFormats() {
        let formats = [format(1...60, multi: false), format(1...30), format(30...30, view: 80), format(90...120, view: 90)]
        let choice = Format.best(in: formats, width: 1920, multiCam: true)
        #expect(choice?.index == 2)
        #expect(choice?.rate == 30)
        #expect(Format.best(in: [format(1...30, width: 1280)], width: 1280, multiCam: true)?.rate == 30)
        #expect(Format.best(in: [format(1...24)], width: 1920, multiCam: false) == nil)
    }

    @Test func ultraHDAlsoFallsBackToThirty() {
        #expect(Format.best(in: [format(1...30, width: 3840)], width: 3840, multiCam: false)?.rate == 30)
        #expect(Format.best(in: [format(1...60, width: 3840)], width: 3840, multiCam: false)?.rate == 60)
    }

    @Test func dualBudgetReducesWindowBeforeMain() {
        let plans = CameraEngine.Plan.choices(width: 1920, dual: true, simple: false)
        #expect(plans.first == .init(main: 1920, rate: 60, inset: 1280, insetRate: 60))
        #expect(plans[1].insetRate == 30)
        #expect(plans.first { $0.inset == 640 }?.rate == 60)
        #expect(plans.first { $0.main == 1280 }?.rate == 60)
        #expect(CameraEngine.Plan.choices(width: 1920, dual: false, simple: true).first?.rate == 30)
    }

    @Test func singleCameraCanUseNonMultiCamSixty() {
        let formats = [format(1...60, multi: false), format(1...30)]
        #expect(Format.best(in: formats, width: 1920, multiCam: false)?.rate == 60)
        #expect(Format.best(in: formats, width: 1920, multiCam: true)?.rate == 30)
    }
}
