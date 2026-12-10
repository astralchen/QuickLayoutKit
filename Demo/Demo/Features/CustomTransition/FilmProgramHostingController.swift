import QuickLayoutKit
import UIKit

class FilmProgramHostingController: LocalizedQuickLayoutHostingController {
    let scrollView = QuickLayoutScrollView()

    var programContent: Layout { EmptyLayout() }

    override var body: Layout {
        ScrollView(scrollView) {
            programContent
                .frame(maxWidth: 680, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
        }
        .safeAreaPadding(0)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = FilmProgram.paper
        navigationItem.largeTitleDisplayMode = .never
        scrollView.contentInsetAdjustmentBehavior = .never
    }
}
