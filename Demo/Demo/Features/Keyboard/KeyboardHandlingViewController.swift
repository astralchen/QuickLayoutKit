//
//  KeyboardHandlingViewController.swift
//  Demo
//
//  Created by Sondra on 2026/1/27.
//

import UIKit
import QuickLayout
import QuickLayoutKit

class KeyboardHandlingViewController: LocalizedQuickLayoutHostingController {

    override var localizedTitleKey: String? { "demo.keyboard.title" }

    private let keyboardView = AnimatedKeyboardResponsiveView()

    override var body: any Layout {
        ZStack {
            keyboardView
        }
    }

    override func reloadLocalizedContent() {
        super.reloadLocalizedContent()
        keyboardView.reloadLocalizedContent()
    }

    override func reloadLayoutDirection(
        _ direction: UIUserInterfaceLayoutDirection
    ) {
        super.reloadLayoutDirection(direction)
        keyboardView.applyLayoutDirection(direction)
        viewIfLoaded?.setNeedsLayout()
    }

}



@available(iOS 17.0, *)
#Preview {
    UINavigationController(rootViewController: KeyboardHandlingViewController())
}
