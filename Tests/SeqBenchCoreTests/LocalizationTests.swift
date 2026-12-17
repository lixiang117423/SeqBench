import XCTest
@testable import SeqBenchCore

final class LocalizationTests: XCTestCase {
    func testDefaultLanguageIsSimplifiedChinese() {
        XCTAssertEqual(AppLanguage.defaultLanguage, .zhHans)
        XCTAssertEqual(AppLanguage.zhHans.displayName, "简体中文")
        XCTAssertEqual(AppLanguage.en.displayName, "English")
        XCTAssertEqual(AppLanguage.zhHans.t("比对", "Align"), "比对")
        XCTAssertEqual(AppLanguage.en.t("比对", "Align"), "Align")
    }

    func testAllCoreEnumsProvideNonEmptyBilingualLabels() {
        for lang in AppLanguage.allCases {
            for item in SequenceType.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
            for item in AlignmentEngine.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
            for item in TreeMethod.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
            for item in DistanceModel.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
            for item in FastTreeModel.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
            for item in GeneticCodeTable.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
            for item in TreeLayoutMode.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
            for item in BranchStyle.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
            for item in SupportFormat.allCases { XCTAssertFalse(item.localizedName(lang).isEmpty) }
        }
    }
}
