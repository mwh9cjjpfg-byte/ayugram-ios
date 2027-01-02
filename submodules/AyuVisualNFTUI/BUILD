load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "AyuVisualNFTUI",
    module_name = "AyuVisualNFTUI",
    srcs = glob(["Sources/**/*.swift"]),
    deps = [
        "//submodules/AccountContext",
        "//submodules/AsyncDisplayKit",
        "//submodules/ComponentFlow",
        "//submodules/Display",
        "//submodules/PresentationDataUtils",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/TelegramCore",
        "//submodules/TelegramPresentationData",
        "//submodules/TelegramStringFormatting",
        "//submodules/TelegramUI/Components/Gifts/GiftAnimationComponent",
    ],
    visibility = ["//visibility:public"],
)
