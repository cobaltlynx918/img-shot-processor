import Foundation
import UIKit
import Vision
import CoreImage
import CoreText
import ImageIO
import UniformTypeIdentifiers

// ============================================================
//  核心图像处理 —— Python 脚本 1:1 移植
//  OCR(Vision) → 定位店名行 → 涂抹 → 提取商品名/金额 → 水印 → 输出
// ============================================================

struct OCRLine {
    var box: [CGPoint]   // 4 点多边形
    var text: String
    var yCenter: CGFloat
    var xCenter: CGFloat
    var h: CGFloat
}

struct ProcessResult {
    var image: UIImage
    var fname: String
    var package: String
    var amount: String
}

final class ImageProcessor {

    static let shared = ImageProcessor()
    private let cfg = AppConfig.shared
    private let log = LogStore.shared

    // 字体缓存
    private var fontCache: [String: UIFont] = [:]

    // ---------- 字体加载（对应 get_font）----------
    private func getFont(_ size: CGFloat) -> UIFont {
        let key = "\(Int(size))"
        if let f = fontCache[key] { return f }
        // 从 Bundle 加载 OTF
        if let url = Bundle.main.url(forResource: cfg.fontName, withExtension: "otf"),
           let provider = CGDataProvider(url: url as CFURL),
           let cgFont = CGFont(provider) {
            CTFontManagerRegisterGraphicsFont(cgFont, nil)
            // iOS 15 兼容：用 PostScript 名称创建 UIFont（不用 init(ctFont:)）
            let ct = CTFontCreateWithGraphicsFont(cgFont, size, nil, nil)
            let ctName = (CTFontCopyPostScriptName(ct) as String?) ?? ""
            if let f = UIFont(name: ctName, size: size) {
                fontCache[key] = f
                return f
            }
        }
        // 回退系统字体
        let f = UIFont.systemFont(ofSize: size, weight: .bold)
        fontCache[key] = f
        return f
    }

    private func w(_ msg: String) {
        if cfg.debugReport { log.log(msg) }
    }

    // ---------- OCR（对应 ocr_vision）----------
    private func ocrVision(_ img: UIImage) -> [OCRLine] {
        // 与原 py 一致：先存 JPEG(quality=88) 再送 Vision
        guard let jpeg = img.jpegData(compressionQuality: 0.88),
              let src = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return [] }
        let W = CGFloat(cg.width), H = CGFloat(cg.height)
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["zh-Hans", "en"]
        // py: req.setRecognitionLevel_(0) → Fast；usesLanguageCorrection 保持系统默认 true
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([request])

        var out: [OCRLine] = []
        for obs in (request.results ?? []) {
            guard let cand = obs.topCandidates(1).first else { continue }
            let txt = cand.string
            let bb = obs.boundingBox
            // VN 归一化左下原点 → 左上原点像素
            let x = bb.minX * W
            let y = (1 - bb.maxY) * H
            let ww = bb.width * W
            let hh = bb.height * H
            let box = [
                CGPoint(x: x, y: y), CGPoint(x: x+ww, y: y),
                CGPoint(x: x+ww, y: y+hh), CGPoint(x: x, y: y+hh)
            ]
            let yc = y + hh/2
            let xc = x + ww/2
            out.append(OCRLine(box: box, text: txt, yCenter: yc, xCenter: xc, h: hh))
        }
        return out
    }

    private func findParenIdx(_ text: String) -> Int {
        for (i, c) in text.enumerated() {
            let v = c.unicodeScalars.first?.value ?? 0
            if v == 65288 || v == 40 { return i }   // （ 或 (
        }
        return -1
    }

    private func calcW(_ s: String) -> Int {
        s.unicodeScalars.reduce(0) { $0 + ($1.value > 127 ? 2 : 1) }
    }

    private func boxYMin(_ b: [CGPoint]) -> CGFloat { b.map{$0.y}.min() ?? 0 }
    private func boxYMax(_ b: [CGPoint]) -> CGFloat { b.map{$0.y}.max() ?? 0 }
    private func boxXMin(_ b: [CGPoint]) -> CGFloat { b.map{$0.x}.min() ?? 0 }
    private func boxXMax(_ b: [CGPoint]) -> CGFloat { b.map{$0.x}.max() ?? 0 }

    // ---------- 水印（对应 add_watermark）----------
    private func addWatermark(_ img: UIImage) -> UIImage {
        let imgW = img.size.width, imgH = img.size.height
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: imgW, height: imgH), format: format)
        return renderer.image { ctx in
            img.draw(in: CGRect(x: 0, y: 0, width: imgW, height: imgH))

            let font = getFont(CGFloat(cfg.watermarkFontSize))
            let text = cfg.watermarkText as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor(red: CGFloat(cfg.watermarkColorR)/255,
                                          green: CGFloat(cfg.watermarkColorG)/255,
                                          blue: CGFloat(cfg.watermarkColorB)/255,
                                          alpha: CGFloat(cfg.watermarkColorA)/255)
            ]
            let tsize = text.size(withAttributes: attrs)
            let tw = tsize.width, th = tsize.height

            // 单块文字（带 padding）
            let pad: CGFloat = 14
            let tileW = tw + pad*2, tileH = th + pad*2
            let tileFmt = UIGraphicsImageRendererFormat(); tileFmt.scale = 1
            let tile = UIGraphicsImageRenderer(size: CGSize(width: tileW, height: tileH), format: tileFmt).image { _ in
                text.draw(at: CGPoint(x: pad, y: pad), withAttributes: attrs)
            }

            // 旋转 tile（传 py 角度，函数内部处理方向）
            let rotated = rotateImage(tile, pyAngle: CGFloat(cfg.watermarkAngle))

            let rw = rotated.size.width, rh = rotated.size.height
            let sx = CGFloat(cfg.watermarkSpacingX), sy = CGFloat(cfg.watermarkSpacingY)

            // py: for y in range(-rh-40, H+rh, SPACING_Y)
            //     offset_x = SPACING_X//2 if ((y//SPACING_Y)%2 == 0) else 0
            // 用 y 的行号判奇偶，不用自增 row；否则水印网格会错开半格
            var y = -rh - 40
            while y < imgH + rh {
                let pyRow = Int(floor(y / sy))
                let parity = ((pyRow % 2) + 2) % 2     // Python 负数取模语义
                let offset = (parity == 0) ? sx/2 : 0
                var x = -rw + offset
                while x < imgW + rw {
                    rotated.draw(at: CGPoint(x: x, y: y))
                    x += sx
                }
                y += sy
            }
        }
    }

    // 旋转图片（expand=true 效果）
    // 注意：py 的 PIL.rotate(-24) 负角是「顺时针」，而 UIKit 坐标下 CGContext.rotate(by:)
    // 传负角是「逆时针」。为与 py 视觉一致，这里对传进来的角度取反。
    private func rotateImage(_ tile: UIImage, pyAngle: CGFloat) -> UIImage {
        let angle = -pyAngle * .pi / 180
        let bound = CGRect(origin: .zero, size: tile.size)
        let rotatedRect = bound.applying(CGAffineTransform(rotationAngle: angle))
        let newW = ceil(abs(rotatedRect.width)), newH = ceil(abs(rotatedRect.height))
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: newW, height: newH), format: fmt).image { ctx in
            let c = ctx.cgContext
            c.translateBy(x: newW/2, y: newH/2)
            c.rotate(by: angle)
            tile.draw(in: CGRect(x: -tile.size.width/2, y: -tile.size.height/2,
                                 width: tile.size.width, height: tile.size.height))
        }
    }

    // ---------- 缩放（对应 Image.resize LANCZOS）----------
    private func resize(_ img: UIImage, to size: CGSize) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = false
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            img.draw(in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        }
    }

    // ---------- exif_transpose ----------
    private func fixOrientation(_ img: UIImage) -> UIImage {
        if img.imageOrientation == .up { return img }
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { _ in
            img.draw(in: CGRect(origin: .zero, size: img.size))
        }
    }

    // ---------- 核心处理（对应 process_one_image）----------
    func processOneImage(_ input: UIImage, originName: String) -> ProcessResult? {
        var pil = fixOrientation(input)
        var W = pil.size.width, H = pil.size.height
        let maxDim = CGFloat(cfg.maxDim)
        if max(W, H) > maxDim {
            let s = maxDim / max(W, H)
            W = W*s; H = H*s
            pil = resize(pil, to: CGSize(width: W, height: H))
        }

        var lines = ocrVision(pil)
        w("原始OCR识别块总数:\(lines.count)")
        if cfg.debugReport {
            for (i, l) in lines.enumerated() { w("OCR[\(i)]: y=\(l.yCenter), txt=「\(l.text)」") }
        }
        // py: lines.sort(key=lambda x: max(p[1] for p in x[0])) → 按 y 下边界升序（从上往下）
        lines.sort { boxYMax($0.box) < boxYMax($1.box) }

        var targetBox: [CGPoint]? = nil
        var targetTxt = ""
        for l in lines {
            let yc = (boxYMin(l.box) + boxYMax(l.box)) / 2
            if yc > H * 0.5 { continue }
            if cfg.targetKeywordsArray.contains(where: { l.text.contains($0) }) || findParenIdx(l.text) != -1 {
                targetBox = l.box
                targetTxt = l.text
                break
            }
        }
        guard let tBox = targetBox else {
            w("未找到顶部店名行，跳过")
            return nil
        }

        // py 中会随「同行带括号块」扩展，故用 var
        var targetYMin = boxYMin(tBox)
        var targetYMax = boxYMax(tBox)
        let targetYCenter = (targetYMin + targetYMax) / 2

        // 找「商家自配/配送」标签框
        var labelBox: [CGPoint]? = nil
        for l in lines {
            if l.text.contains("商家自配") || l.text.contains("商家配送") {
                let lc = (boxYMin(l.box) + boxYMax(l.box)) / 2
                if abs(targetYCenter - lc) < 40 { labelBox = l.box; break }
            }
        }

        // 计算涂抹起点 x
        var eraseStartX: CGFloat? = nil
        let idx = findParenIdx(targetTxt)
        if idx != -1 {
            let totalW = calcW(targetTxt)
            let prefixW = calcW(String(targetTxt.prefix(idx)))
            let xmin = boxXMin(tBox), xmax = boxXMax(tBox)
            let ratio = totalW > 0 ? CGFloat(prefixW)/CGFloat(totalW) : 0
            eraseStartX = xmin + (xmax - xmin) * ratio
        } else {
            for l in lines {
                if l.box == tBox { continue }
                let y2c = (boxYMin(l.box) + boxYMax(l.box)) / 2
                if abs(targetYCenter - y2c) < 35 && findParenIdx(l.text) != -1 {
                    eraseStartX = boxXMin(l.box)
                    // py: target_y_min/max 同步扩展，否则涂抹高度不够、顶部文字残留
                    targetYMin = min(targetYMin, boxYMin(l.box))
                    targetYMax = max(targetYMax, boxYMax(l.box))
                    break
                }
            }
        }
        guard var esx = eraseStartX else {
            w("未找到左括号，跳过")
            return nil
        }
        _ = esx

        // 涂抹与裁剪
        let cropY = max(0, Int(targetYMin - CGFloat(cfg.paddingTop)))
        let outH = H - CGFloat(cropY)
        let cropFmt = UIGraphicsImageRendererFormat(); cropFmt.scale = 1
        var resultImg = UIGraphicsImageRenderer(size: CGSize(width: W, height: outH), format: cropFmt).image { _ in
            pil.draw(in: CGRect(x: 0, y: -CGFloat(cropY), width: W, height: H))
        }

        var fx1 = max(0, Int(esx + CGFloat(cfg.eraseShiftRight)))
        var fx2 = Int(resultImg.size.width)
        if let lb = labelBox {
            fx2 = Int(min(boxXMin(lb) - CGFloat(cfg.erasePaddingRight), CGFloat(fx2)))
        }
        let py1 = max(0, Int(targetYMin - CGFloat(cropY) - CGFloat(cfg.erasePaddingY)))
        let py2 = min(Int(resultImg.size.height), Int(targetYMax - CGFloat(cropY) + CGFloat(cfg.erasePaddingY)))

        if fx1 < fx2 && py1 < py2 {
            let eraseFmt = UIGraphicsImageRendererFormat(); eraseFmt.scale = 1
            resultImg = UIGraphicsImageRenderer(size: resultImg.size, format: eraseFmt).image { _ in
                resultImg.draw(in: CGRect(origin: .zero, size: resultImg.size))
                UIColor(red: CGFloat(cfg.eraseFillR)/255, green: CGFloat(cfg.eraseFillG)/255,
                        blue: CGFloat(cfg.eraseFillB)/255, alpha: 1).setFill()
                UIRectFill(CGRect(x: fx1, y: py1, width: fx2-fx1, height: py2-py1))
            }
            w("涂抹成功")
        } else {
            return nil
        }

        // 提取商品名（对应 Python 的 price_boxes 逻辑）
        var priceBoxes: [(box: [CGPoint], txt: String)] = []
        for l in lines { if l.text.contains("优惠后") { priceBoxes.append((l.box, l.text)) } }

        var productNames: [String] = []
        let excludeKeywords = ["商品原价", "打包费", "配送费", "红包", "优惠"]
        let blacklist = cfg.blacklistArray
        let cores = cfg.coreWordsArray

        for (pb, _) in priceBoxes {
            let pYCenter = (boxYMin(pb) + boxYMax(pb)) / 2
            let pXMin = boxXMin(pb)
            var candidates: [(h: CGFloat, txt: String, yc: CGFloat, xc: CGFloat)] = []
            for l in lines {
                if boxXMax(l.box) > pXMin { continue }
                if abs(l.yCenter - pYCenter) >= 35 { continue }
                if excludeKeywords.contains(where: { l.text.contains($0) }) { continue }
                if blacklist.contains(where: { l.text.contains($0) }) { continue }
                candidates.append((l.h, l.text, l.yCenter, l.xCenter))
            }
            guard !candidates.isEmpty else { continue }
            candidates.sort { $0.h > $1.h }
            var title = candidates[0].txt.trimmingCharacters(in: CharacterSet(charactersIn: " •·・-"))
            let titleYC = candidates[0].yc
            let titleXC = candidates[0].xc

            // 单点补丁：杯饮料随心选 → 向左找 1/2
            if title == "杯饮料随心选" {
                for l in lines {
                    if abs(l.yCenter - titleYC) < 35 && l.xCenter < titleXC && (l.text == "1" || l.text == "2") {
                        title = l.text + title
                        w("补数字成功:\(title)")
                        break
                    }
                }
            }

            // 核心词截断（长词优先）
            for core in cores {
                if let r = title.range(of: core) {
                    title = String(title[r.lowerBound...])
                    break
                }
            }

            // 清理乱码
            title = title.replacingOccurrences(of: "折兰山", with: "肯德基")
                         .replacingOccurrences(of: "折以当", with: "")
                         .trimmingCharacters(in: .whitespaces)
            for (full, short) in cfg.shortNamesMap {
                title = title.replacingOccurrences(of: full, with: short)
            }
            if !productNames.contains(title) { productNames.append(title) }
        }

        var rawPackage = productNames.joined(separator: "+")
                            .replacingOccurrences(of: "2 杯", with: "2杯")
                            .replacingOccurrences(of: "1 杯", with: "1杯")
        if rawPackage.isEmpty { rawPackage = "未找到套餐" }
        rawPackage = rawPackage.replacingOccurrences(of: "（", with: "(")
                               .replacingOccurrences(of: "）", with: ")")

        // 提取金额
        var payAmount = "未找到金额"
        var moneyCands: [(y: CGFloat, txt: String)] = []
        for l in lines {
            if l.text.range(of: "[¥￥Yy]\\s*\\d", options: .regularExpression) != nil {
                moneyCands.append((boxYMax(l.box), l.text))
            }
        }
        moneyCands.sort { $0.y > $1.y }
        if let first = moneyCands.first {
            let nums = matches(first.txt, pattern: "\\d+(?:\\.\\d+)?")
            if let n = nums.first { payAmount = n }
        }
        var cleanAmount = "未知金额"
        if payAmount != "未找到金额", let dbl = Double(payAmount) {
            cleanAmount = String(Int(dbl))
        }

        // 水印
        resultImg = addWatermark(resultImg)

        // 文件名
        let cleanPackage = rawPackage.replacingOccurrences(of: " ", with: "")
        let fname: String
        if cleanAmount != "未知金额" && rawPackage != "未找到套餐" {
            fname = "\(cleanAmount)吃\(cleanPackage).png"
        } else {
            fname = "\( (originName as NSString).deletingPathExtension )_processed.png"
        }
        w("最终输出套餐文本:\(cleanAmount)吃\(rawPackage)")

        return ProcessResult(image: resultImg, fname: fname, package: rawPackage, amount: cleanAmount)
    }

    private func matches(_ text: String, pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        let rs = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        return rs.compactMap { r in
            if let range = Range(r.range, in: text) { return String(text[range]) }
            return nil
        }
    }
}
