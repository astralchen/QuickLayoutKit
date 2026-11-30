import UIKit

/// 视频频道与播放控件共用的强调色，随系统外观变化。
enum VideoTheme {
    static let accent = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.36, green: 0.91, blue: 0.65, alpha: 1) :
            UIColor(red: 0.02, green: 0.45, blue: 0.29, alpha: 1)
    }
}
