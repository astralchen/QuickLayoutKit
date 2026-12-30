"""生成含旧库回退、候选包原测试及迁入内部测试的独立 Swift Package。"""

from prepare import prepare
from test_ownership import install_package


if __name__ == "__main__":
    package = prepare()
    install_package(package)
    print(package)
