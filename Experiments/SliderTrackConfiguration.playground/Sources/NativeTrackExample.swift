import UIKit

/// 拖动三个原生滑块可对比相同范围内的吸附、连续选择和自定义刻度。
@available(iOS 26, *)
public final class NativeTrackExample: UIViewController {
    public override func viewDidLoad() {
        super.viewDidLoad()
        preferredContentSize = CGSize(width: 390, height: 480)
        view.backgroundColor = .systemBackground
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 16
        rows.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rows)
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            rows.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            rows.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24)
        ])
        func add(_ title: String, id: String, configuration: UISlider.TrackConfiguration) {
            let label = UILabel()
            let slider = UISlider()
            slider.accessibilityIdentifier = id
            slider.maximumValue = 100
            slider.trackConfiguration = configuration
            slider.value = 62
            label.text = "\(title)  \(Int(slider.value.rounded()))"
            slider.addAction(UIAction { [weak slider, weak label] _ in
                guard let slider else { return }
                label?.text = "\(title)  \(Int(slider.value.rounded()))"
            }, for: .valueChanged)
            rows.addArrangedSubview(label)
            rows.addArrangedSubview(slider)
        }
        add("五档刻度", id: "discrete", configuration: .init(neutralValue: 0.5, enabledRange: 0.25...0.75, numberOfTicks: 5))
        add("连续取值", id: "continuous", configuration: .init(allowsTickValuesOnly: false, neutralValue: 0.5, enabledRange: 0.25...0.75, numberOfTicks: 5))
        add("章节", id: "chapters", configuration: .init(ticks: [
            .init(position: 0, title: "片头"),
            .init(position: 0.4, title: "正片", image: UIImage(systemName: "film")),
            .init(position: 1, title: "片尾")
        ]))
    }
}
