import Testing
import UIKit
@testable import QuickLayoutKitUIKit

@MainActor
struct QuickLayoutSliderHapticsTests {
    private final class Feedback: UISelectionFeedbackGenerator {
        var selections = 0
        override func selectionChanged() { selections += 1 }
    }

    private final class Touch: UITouch {
        var x: CGFloat = 0
        override func location(in view: UIView?) -> CGPoint { CGPoint(x: x, y: 22) }
    }

    @Test(arguments: [false, true])
    func draggingSignalsSelectableTicksEvenBetweenTouchSamples(rtl: Bool) {
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        slider.sliderStyle = .thumbless
        slider.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
        slider.isContinuous = false
        slider.trackConfiguration = .init(allowsTickValuesOnly: false, enabledRange: 0.1...0.9,
                                          ticks: [0.05, 0.25, 0.5, 0.75, 0.95].map { .init(position: $0) })
        let feedback = Feedback()
        slider.tickFeedback = feedback
        let touch = Touch()
        func move(_ x: CGFloat) {
            touch.x = rtl ? 200 - x : x
            #expect(slider.continueTracking(touch, with: nil))
        }
        touch.x = rtl ? 200 : 0
        #expect(slider.beginTracking(touch, with: nil))
        #expect(feedback.selections == 0)
        move(49)
        move(52)
        #expect(feedback.selections == 1 && slider.value == 0.25)
        move(60)
        #expect(feedback.selections == 1)
        move(50)
        #expect(feedback.selections == 2)
        move(175)
        #expect(feedback.selections == 3)
        move(90)
        #expect(feedback.selections == 4)
        slider.cancelTracking(with: nil)
        slider.value = 0.75
        slider.accessibilityDecrement()
        #expect(feedback.selections == 4)
    }

    @Test func discreteSelectionAndReleaseCoalesceFeedback() {
        let slider = QuickLayoutSlider(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        slider.sliderStyle = .thumbless
        slider.trackConfiguration = .init(numberOfTicks: 3)
        let feedback = Feedback()
        slider.tickFeedback = feedback
        let touch = Touch()
        #expect(slider.beginTracking(touch, with: nil))
        touch.x = 70
        #expect(slider.continueTracking(touch, with: nil))
        touch.x = 110
        slider.endTracking(touch, with: nil)
        #expect(slider.value == 0.5 && feedback.selections == 1)
        slider.trackConfiguration = nil
        #expect(slider.beginTracking(touch, with: nil))
        touch.x = 200
        slider.endTracking(touch, with: nil)
        #expect(feedback.selections == 1)
    }
}
