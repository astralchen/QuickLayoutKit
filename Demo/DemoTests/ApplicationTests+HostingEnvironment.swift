import AVFAudio
import CoreGraphics
import Testing
import UIKit
import AppLocalization
import QuickLayoutKit
@_spi(Testing) import QuickLayoutKitUIKit
@testable import Demo

extension ApplicationTests {

    @Test func quickLayoutViewMeasuresHostedContent() {
        let label = UILabel()
        label.text = "QuickLayoutKit"
        label.font = .systemFont(ofSize: 17)

        let hostingView = QuickLayoutView {
            label
                .padding(.all, 12)
        }

        let measuredSize = hostingView.sizeThatFits(in: CGSize(width: 240, height: CGFloat.greatestFiniteMagnitude))

        #expect(measuredSize.width > 0)
        #expect(measuredSize.height > 17)
    }

    @Test func hostingControllerUsesReusableQuickLayoutView() {
        let label = UILabel()
        label.text = "Hosted"

        let viewController = QuickLayoutHostingController {
            label
                .padding(.all, 8)
        }

        viewController.loadViewIfNeeded()

        #expect(viewController.view is QuickLayoutView)
        #expect(viewController.sizeThatFits(in: CGSize(width: 200, height: CGFloat.greatestFiniteMagnitude)).height > 0)
    }

    @Test func listCellMeasuresQuickLayoutContent() {
        let titleLabel = UILabel()
        titleLabel.text = "Title"
        let messageLabel = UILabel()
        messageLabel.text = "A long message that should wrap inside the proposed collection cell width."
        messageLabel.numberOfLines = 0

        final class MessageCell: QuickLayoutCollectionViewCell {
            override func quickLayoutFlexibility(for axis: Axis) -> Flexibility {
                axis == .horizontal ? .fixedSize : .fullyFlexible
            }
        }
        let cell = MessageCell {
            VStack(alignment: .leading, spacing: 4) {
                titleLabel
                messageLabel
            }
            .padding(.all, 12)
        }

        #expect(cell.contentConfiguration != nil)
        #expect(cell.contentView is UIContentView)

        let size = cell.sizeThatFits(CGSize(width: 180, height: 44))

        #expect(size.width == 180)
        #expect(size.height > 44)

        // UIKit 的自适应入口必须读取同一个 body，并尊重 required 轴约束。
        let fitted = cell.systemLayoutSizeFitting(
            CGSize(width: 180, height: 44),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        #expect(fitted == size)
        let fixed = cell.systemLayoutSizeFitting(
            CGSize(width: 180, height: 44),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .required
        )
        #expect(fixed == CGSize(width: 180, height: 44))
    }

    @Test func directionalEnvironmentHelpersRespectLayoutDirection() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        view.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 1, leading: 2, bottom: 3, trailing: 4)
        view.semanticContentAttribute = .forceRightToLeft

        let margins = view.quickLayoutDirectionalLayoutMargins

        #expect(margins.top == 1)
        #expect(margins.leading == 2)
        #expect(margins.bottom == 3)
        #expect(margins.trailing == 4)
    }

    @Test func quickLayoutEnvironmentReflectsCurrentUIViewState() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        view.semanticContentAttribute = .forceRightToLeft
        view.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 16, trailing: 20)

        let environment = view.quickLayoutEnvironment

        #expect(environment.layoutDirection == .rightToLeft)
        #expect(environment.preferredContentSizeCategory == view.traitCollection.preferredContentSizeCategory)
        #expect(environment.horizontalSizeClass == view.traitCollection.horizontalSizeClass)
        #expect(environment.verticalSizeClass == view.traitCollection.verticalSizeClass)
        #expect(environment.userInterfaceStyle == view.traitCollection.userInterfaceStyle)
        #expect(environment.displayScale == view.traitCollection.displayScale)
        #expect(environment.layoutMargins.leading == 12)
        #expect(environment.containerSize == CGSize(width: 320, height: 480))
        #expect(view.quickLayoutDirection == .rightToLeft)
    }

    @Test func quickLayoutEnvironmentReportsPublicChanges() {
        let previous = QuickLayoutEnvironment(
            layoutDirection: .leftToRight,
            preferredContentSizeCategory: .large,
            horizontalSizeClass: .compact,
            verticalSizeClass: .regular,
            userInterfaceStyle: .light,
            displayScale: 2,
            safeAreaInsets: .init(top: 0, leading: 0, bottom: 0, trailing: 0),
            layoutMargins: .init(top: 8, leading: 8, bottom: 8, trailing: 8),
            containerSize: CGSize(width: 375, height: 480)
        )
        let current = QuickLayoutEnvironment(
            layoutDirection: .rightToLeft,
            preferredContentSizeCategory: .large,
            horizontalSizeClass: .compact,
            verticalSizeClass: .regular,
            userInterfaceStyle: .light,
            displayScale: 2,
            safeAreaInsets: .init(top: 0, leading: 0, bottom: 34, trailing: 0),
            layoutMargins: .init(top: 8, leading: 8, bottom: 8, trailing: 8),
            containerSize: CGSize(width: 320, height: 480)
        )

        let changes = current.changes(from: previous)

        #expect(changes == [.layoutDirection, .safeArea, .containerSize])
        #expect(QuickLayoutEnvironmentChangeReason.all.isSuperset(of: changes))
    }

    @Test func quickLayoutViewNotifiesEnvironmentChangesFromMargins() {
        let hostingView = EnvironmentRecordingQuickLayoutView()
        hostingView.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        hostingView.layoutMargins = UIEdgeInsets(top: 1, left: 2, bottom: 3, right: 4)
        hostingView.layoutIfNeeded()

        hostingView.layoutMargins = UIEdgeInsets(top: 5, left: 6, bottom: 7, right: 8)
        hostingView.layoutMarginsDidChange()

        #expect(hostingView.environmentChanges.contains { $0.reason.contains(.layoutMargins) })
        #expect(hostingView.environmentChanges.last?.environment.layoutMargins.leading == 6)
    }

    @Test func diagnosticsRecordsLayoutPasses() {
        QuickLayoutDiagnostics.reset()
        QuickLayoutDiagnostics.isEnabled = true
        QuickLayoutDiagnostics.recordLayoutPass(for: "TestView", measuredSize: CGSize(width: 10, height: 20))

        let snapshot = QuickLayoutDiagnostics.snapshot()

        #expect(snapshot.totalLayoutPasses == 1)
        #expect(snapshot.entries.first?.viewName == "TestView")

        QuickLayoutDiagnostics.isEnabled = false
        QuickLayoutDiagnostics.reset()
    }
}

private final class EnvironmentRecordingQuickLayoutView: QuickLayoutView {

    var environmentChanges: [(environment: QuickLayoutEnvironment, reason: QuickLayoutEnvironmentChangeReason)] = []

    override func quickLayoutEnvironmentDidChange(
        _ environment: QuickLayoutEnvironment,
        reason: QuickLayoutEnvironmentChangeReason
    ) {
        super.quickLayoutEnvironmentDidChange(environment, reason: reason)
        environmentChanges.append((environment, reason))
    }
}
