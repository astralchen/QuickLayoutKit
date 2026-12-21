import UIKit

/// 将属性包装器中的控制器类型绑定到声明属性的具体子类。
public protocol ViewControllerInvalidationProviding: AnyObject {}

extension UIViewController: ViewControllerInvalidationProviding {}

extension ViewControllerInvalidationProviding where Self: UIViewController {
    /// 值变化时对当前控制器执行指定的更新，例如 `@Invalidating(.statusBarAppearance)`。
    public typealias Invalidating<Value: Equatable> = UIViewController.InvalidatingProperty<Self, Value>
}

extension UIViewController {
    /// 由控制器执行的更新。泛型参数决定哪些控制器可以使用该策略。
    public struct Invalidation<Controller: UIViewController> {
        fileprivate let update: @MainActor (Controller) -> Void

        public init(_ update: @escaping @MainActor (Controller) -> Void) {
            self.update = update
        }

        /// 请求已加载的根视图重新布局，首次加载时直接使用最新的属性值。
        public static var layout: Self { Self { $0.viewIfLoaded?.setNeedsLayout() } }

        public static var statusBarAppearance: Self { Self { $0.setNeedsStatusBarAppearanceUpdate() } }
        public static var homeIndicatorAutoHidden: Self { Self { $0.setNeedsUpdateOfHomeIndicatorAutoHidden() } }
        public static var screenEdgesDeferringSystemGestures: Self {
            Self { $0.setNeedsUpdateOfScreenEdgesDeferringSystemGestures() }
        }

        @available(iOS 16.0, *)
        public static var supportedInterfaceOrientations: Self { Self { $0.setNeedsUpdateOfSupportedInterfaceOrientations() } }

        @available(iOS 17.0, *)
        public static var contentUnavailableConfiguration: Self { Self { $0.setNeedsUpdateContentUnavailableConfiguration() } }

        @available(iOS 26.0, *)
        public static var properties: Self { Self { $0.setNeedsUpdateProperties() } }
    }

    /// 使用控制器继承的 `@Invalidating` 声明属性，编译器会检查策略是否适用。
    @propertyWrapper
    public struct InvalidatingProperty<Controller: UIViewController, Value: Equatable> {
        private var value: Value
        private let invalidations: [Invalidation<Controller>]

        public init(wrappedValue: Value, _ first: Invalidation<Controller>, _ additional: Invalidation<Controller>...) {
            value = wrappedValue
            invalidations = [first] + additional
        }

        @available(*, unavailable, message: "请在 UIViewController 子类的实例属性上使用 @Invalidating")
        public var wrappedValue: Value {
            get { fatalError() }
            set { fatalError() }
        }

        @MainActor
        public static subscript(
            _enclosingInstance controller: Controller,
            wrapped _: ReferenceWritableKeyPath<Controller, Value>,
            storage storage: ReferenceWritableKeyPath<Controller, Self>
        ) -> Value {
            get { controller[keyPath: storage].value }
            set {
                let previous = controller[keyPath: storage].value
                controller[keyPath: storage].value = newValue
                guard previous != newValue else { return }
                for invalidation in controller[keyPath: storage].invalidations {
                    invalidation.update(controller)
                }
            }
        }
    }
}

extension UIViewController.Invalidation where Controller: QuickLayoutHostingController {
    /// 属性改变内容的理想尺寸时，通知已加载的宿主重新测量，并按 `sizingOptions` 发布尺寸。
    public static var contentSize: Self {
        Self { controller in
            guard let view = controller.viewIfLoaded else { return }
            view.invalidateIntrinsicContentSize()
            view.setNeedsLayout()
        }
    }
}

extension UIViewController.InvalidatingProperty where Controller: QuickLayoutHostingController {
    /// 宿主控制器中，无参数的 `@Invalidating` 等同于 `@Invalidating(.layout)`。
    public init(wrappedValue: Value) {
        self.init(wrappedValue: wrappedValue, .layout)
    }
}
