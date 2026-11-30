import Foundation
import SwiftUI

// ============================================================
//  可配置参数 —— 对应 Python 脚本的「全局配置区」
//  所有偏移参数一比一移植，默认值与 Python 完全一致。
//  改这里不用重新编译 IPA：设置页直接改，存 UserDefaults。
// ============================================================

final class AppConfig: ObservableObject {
    static let shared = AppConfig()

    // ---- 调试 ----
    @Published var debugReport: Bool {
        didSet { save() }
    }
    // ---- 水印 ----
    @Published var watermarkText: String { didSet { save() } }
    @Published var watermarkFontSize: Double { didSet { save() } }
    @Published var watermarkColorR: Double { didSet { save() } }
    @Published var watermarkColorG: Double { didSet { save() } }
    @Published var watermarkColorB: Double { didSet { save() } }
    @Published var watermarkColorA: Double { didSet { save() } }
    @Published var watermarkAngle: Double { didSet { save() } }
    @Published var watermarkSpacingX: Double { didSet { save() } }
    @Published var watermarkSpacingY: Double { didSet { save() } }
    // ---- 截取与涂抹 ----
    @Published var targetKeywords: String { didSet { save() } }   // 逗号分隔
    @Published var paddingTop: Double { didSet { save() } }
    @Published var maxDim: Double { didSet { save() } }
    @Published var fontName: String { didSet { save() } }
    @Published var eraseFillR: Double { didSet { save() } }
    @Published var eraseFillG: Double { didSet { save() } }
    @Published var eraseFillB: Double { didSet { save() } }
    @Published var eraseShiftRight: Double { didSet { save() } }
    @Published var erasePaddingRight: Double { didSet { save() } }
    @Published var erasePaddingY: Double { didSet { save() } }
    @Published var outputDirName: String { didSet { save() } }
    // ---- 业务规则 ----
    @Published var shortNamesMapRaw: String { didSet { save() } }     // "全名=>简称,全名2=>简称2"
    @Published var blacklistKeywords: String { didSet { save() } }    // 逗号分隔
    @Published var coreWordsRaw: String { didSet { save() } }         // 换行分隔，长词在前

    private let kPrefix = "shotcfg_v1_"

    private init() {
        let d = UserDefaults.standard
        let pf = "shotcfg_v1_"   // 局部常量，避免初始化期间引用 self
        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: pf+k) as? Bool ?? def }
        func s(_ k: String, _ def: String) -> String { d.string(forKey: pf+k) ?? def }
        func f(_ k: String, _ def: Double) -> Double {
            if d.object(forKey: pf+k) != nil { return d.double(forKey: pf+k) }
            return def
        }

        debugReport      = b("debugReport", true)
        watermarkText    = s("watermarkText", "@吃喝必省客")
        watermarkFontSize = f("watermarkFontSize", 40)
        watermarkColorR  = f("watermarkColorR", 0)
        watermarkColorG  = f("watermarkColorG", 0)
        watermarkColorB  = f("watermarkColorB", 0)
        watermarkColorA  = f("watermarkColorA", 100)     // Python (0,0,0,100)
        watermarkAngle   = f("watermarkAngle", -24)
        watermarkSpacingX = f("watermarkSpacingX", 360)
        watermarkSpacingY = f("watermarkSpacingY", 270)

        targetKeywords   = s("targetKeywords", "肯德基,麦当劳,宅急送,麦咖啡")
        paddingTop       = f("paddingTop", 15)
        maxDim           = f("maxDim", 2800)
        fontName         = s("fontName", "SourceHanSansBold")   // 无扩展名
        eraseFillR       = f("eraseFillR", 255)
        eraseFillG       = f("eraseFillG", 255)
        eraseFillB       = f("eraseFillB", 255)
        eraseShiftRight  = f("eraseShiftRight", 22)
        erasePaddingRight = f("erasePaddingRight", 15)
        erasePaddingY    = f("erasePaddingY", 4)
        outputDirName    = s("outputDirName", "团购处理_输出结果")

        shortNamesMapRaw = s("shortNamesMapRaw", "桂花风味酸梅汤=>酸梅汤")
        blacklistKeywords = s("blacklistKeywords", "天府椒麻香辣粉,肯德基天府椒麻香辣粉")
        coreWordsRaw     = s("coreWordsRaw", """
经典主食买一送一
肯德基炸鸡饮料餐
避风塘风味香骨鸡块
新奥尔良烤翅根桶
2 杯饮料随心选
1 杯饮料随心选
2杯饮料随心选
1杯饮料随心选
杯饮料随心选
秘汁全鸡
肯德基
葡式蛋挞
V50餐
避风塘
香骨鸡块
炸鸡
原味鸡
烤翅根桶
""")
    }

    func save() {
        let d = UserDefaults.standard
        d.set(debugReport, forKey: kPrefix+"debugReport")
        d.set(watermarkText, forKey: kPrefix+"watermarkText")
        d.set(watermarkFontSize, forKey: kPrefix+"watermarkFontSize")
        d.set(watermarkColorR, forKey: kPrefix+"watermarkColorR")
        d.set(watermarkColorG, forKey: kPrefix+"watermarkColorG")
        d.set(watermarkColorB, forKey: kPrefix+"watermarkColorB")
        d.set(watermarkColorA, forKey: kPrefix+"watermarkColorA")
        d.set(watermarkAngle, forKey: kPrefix+"watermarkAngle")
        d.set(watermarkSpacingX, forKey: kPrefix+"watermarkSpacingX")
        d.set(watermarkSpacingY, forKey: kPrefix+"watermarkSpacingY")
        d.set(targetKeywords, forKey: kPrefix+"targetKeywords")
        d.set(paddingTop, forKey: kPrefix+"paddingTop")
        d.set(maxDim, forKey: kPrefix+"maxDim")
        d.set(fontName, forKey: kPrefix+"fontName")
        d.set(eraseFillR, forKey: kPrefix+"eraseFillR")
        d.set(eraseFillG, forKey: kPrefix+"eraseFillG")
        d.set(eraseFillB, forKey: kPrefix+"eraseFillB")
        d.set(eraseShiftRight, forKey: kPrefix+"eraseShiftRight")
        d.set(erasePaddingRight, forKey: kPrefix+"erasePaddingRight")
        d.set(erasePaddingY, forKey: kPrefix+"erasePaddingY")
        d.set(outputDirName, forKey: kPrefix+"outputDirName")
        d.set(shortNamesMapRaw, forKey: kPrefix+"shortNamesMapRaw")
        d.set(blacklistKeywords, forKey: kPrefix+"blacklistKeywords")
        d.set(coreWordsRaw, forKey: kPrefix+"coreWordsRaw")
    }

    func resetDefaults() {
        let d = UserDefaults.standard
        for k in ["debugReport","watermarkText","watermarkFontSize","watermarkColorR","watermarkColorG",
                  "watermarkColorB","watermarkColorA","watermarkAngle","watermarkSpacingX","watermarkSpacingY",
                  "targetKeywords","paddingTop","maxDim","fontName","eraseFillR","eraseFillG","eraseFillB",
                  "eraseShiftRight","erasePaddingRight","erasePaddingY","outputDirName",
                  "shortNamesMapRaw","blacklistKeywords","coreWordsRaw"] {
            d.removeObject(forKey: kPrefix+k)
        }
        // 重新触发 init 读取默认值
        let fresh = AppConfig()
        debugReport = fresh.debugReport; watermarkText = fresh.watermarkText
        watermarkFontSize = fresh.watermarkFontSize; watermarkColorR = fresh.watermarkColorR
        watermarkColorG = fresh.watermarkColorG; watermarkColorB = fresh.watermarkColorB
        watermarkColorA = fresh.watermarkColorA; watermarkAngle = fresh.watermarkAngle
        watermarkSpacingX = fresh.watermarkSpacingX; watermarkSpacingY = fresh.watermarkSpacingY
        targetKeywords = fresh.targetKeywords; paddingTop = fresh.paddingTop; maxDim = fresh.maxDim
        fontName = fresh.fontName; eraseFillR = fresh.eraseFillR; eraseFillG = fresh.eraseFillG
        eraseFillB = fresh.eraseFillB; eraseShiftRight = fresh.eraseShiftRight
        erasePaddingRight = fresh.erasePaddingRight; erasePaddingY = fresh.erasePaddingY
        outputDirName = fresh.outputDirName; shortNamesMapRaw = fresh.shortNamesMapRaw
        blacklistKeywords = fresh.blacklistKeywords; coreWordsRaw = fresh.coreWordsRaw
    }

    var targetKeywordsArray: [String] {
        targetKeywords.split(separator: ",").map{ String($0).trimmingCharacters(in: .whitespaces) }.filter{ !$0.isEmpty }
    }
    var blacklistArray: [String] {
        blacklistKeywords.split(separator: ",").map{ String($0).trimmingCharacters(in: .whitespaces) }.filter{ !$0.isEmpty }
    }
    var coreWordsArray: [String] {
        coreWordsRaw.split(separator: "\n").map{ String($0).trimmingCharacters(in: .whitespaces) }.filter{ !$0.isEmpty }
    }
    var shortNamesMap: [(String,String)] {
        shortNamesMapRaw.components(separatedBy: ",").compactMap { part in
            let kv = part.components(separatedBy: "=>")
            if kv.count >= 2 {
                return (kv[0].trimmingCharacters(in: .whitespaces), kv[1].trimmingCharacters(in: .whitespaces))
            }
            return nil
        }
    }
}

// ============================================================
//  日志中心（真机看不到 console，把日志存本地）
// ============================================================
final class LogStore: ObservableObject {
    static let shared = LogStore()
    @Published var lines: [String] = []
    private let kKey = "shot_logs_v1"

    init() {
        if let arr = UserDefaults.standard.array(forKey: kKey) as? [String] { lines = arr }
    }
    func log(_ s: String) {
        let ts = DateFormatter(); ts.dateFormat = "HH:mm:ss"
        lines.append("[\(ts.string(from: Date()))] \(s)")
        if lines.count > 1000 { lines.removeFirst(lines.count-1000) }
        UserDefaults.standard.set(lines, forKey: kKey)
    }
    func clear() {
        lines.removeAll()
        UserDefaults.standard.set(lines, forKey: kKey)
    }
}
