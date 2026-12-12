import Foundation

/// Recognizes complete, explicit care statements. Unknown wording stays read-only.
enum LocalizedCareInput {
    private static let han = #"\p{Han}"#
    private static let spanish = #"\b(?:biber[oó]n|pa[nñ]al(?:es)?|siesta|amamant\w*|mam[oó]|pecho|anota|registra|registrar|tom[oó]|durmi[oó]|cambi[eé]|c[aá]mbialo|bebi[oó]|termin[oó]|revis[eé]|mir[eé]|seco|mojado|sucio|voy a|va a|vamos a|quiero|quisiera|queremos|ma[nñ]ana|necesito|debo|podemos|pienso|podr[ií]a|pr[oó]xim[oa]|[uú]ltim[oa]|cu[aá]ndo|cu[aá]nt[oa]|qu[eé]|hoy|hola|corrige|correcci[oó]n|en realidad)\b|[¿¡]"#

    static func language(of text: String) -> AppLanguage? {
        if text.range(of: han, options: .regularExpression) != nil { return .simplifiedChinese }
        if text.range(of: spanish, options: [.regularExpression, .caseInsensitive]) != nil { return .spanish }
        return nil
    }

    static func reply(to submitted: String, previous: CareKind?) -> PipReply? {
        let source = self.language(of: submitted)
        let text = normalized(submitted)
        guard let source else { return nil }

        let chinese = source != .spanish
        if let interpreted = write(text, previous: previous, chinese: chinese) {
            return interpreted
        }
        if !isReadOnly(text), !deniesEvent(text), let entries = writeGroup(text, chinese: chinese) {
            return .log(entries)
        }
        if isReadOnly(submitted) {
            let question = text.trimmingCharacters(in: CharacterSet(charactersIn: "¿?？"))
            if matches(question, #"^(?:que paso la ultima vez|最近发生了什么|最近發生了什麼)"#) { return .lookup(.latestEvent) }
            if matches(question, #"^(?:que hay en los proximos 30 minutos|接下来 30 分钟|接下來 30 分鐘)"#) { return .lookup(.upcomingCheckIns) }
            if matches(question, #"^(?:que recuerdas|你都记得什么|你都記得什麼)"#) { return .lookup(.routine) }
            if matches(question, #"^(?:cuando fue mi ultima toma|我上次是什么时候喝奶的|我上次是什麼時候喝奶的)"#) { return .lookup(.latestFeed) }
        }
        if isReadOnly(submitted), let topic = topic(in: text) {
            switch topic {
            case .bottle: return .lookup(.latestBottle)
            case .diaper: return .lookup(.latestDiaper)
            case .nursing: return .lookup(.latestNursing)
            case .nap: return .lookup(.latestNap)
            }
        }
        return .clarification("")
    }

    static func isReadOnly(_ submitted: String) -> Bool {
        let text = normalized(submitted)
        if submitted.contains("?") || submitted.contains("？") || submitted.contains("¿") { return true }
        return matches(text, #"^(?:cuanto|cuanta|cuando|cual|como|donde|que|quien|por que|hace cuanto)\b|[吗嗎么麼呢]|(?:多少|多久|几时|幾時|几点|幾點|什么时候|什麼時候|有没有|有沒有|是否|怎么|怎麼)"#)
    }

    static func deniesEvent(_ submitted: String) -> Bool {
        matches(normalized(submitted), #"\b(?:no|nunca|jamas|tampoco|sin|ni|ningun[oa]?|not|never|none)\b|[没沒未不無无]|別|别"#)
    }

    static func topic(in submitted: String) -> CareKind? {
        let text = normalized(submitted)
        if matches(text, #"\bpanal(?:es)?\b|尿[布片]|纸尿裤|紙尿褲"#) { return .diaper }
        if matches(text, #"\b(?:biberon|mililitros?)\b|奶瓶|瓶喂|瓶餵|毫升|奶瓶喂养|奶瓶餵養"#) { return .bottle }
        if matches(text, #"\b(?:amamant\w*|mamo|pecho)\b|母乳喂养|母乳餵養|亲喂|親餵|哺乳|乳房|奶[左側右侧]"#) { return .nursing }
        if matches(text, #"\b(?:siesta|durmio)\b|小睡|午睡|睡觉|睡覺|睡了"#) { return .nap }
        return nil
    }

    enum Help { case greeting, identity, capabilities, logging }

    static func trackingHelp(_ submitted: String) -> Help? {
        let text = normalized(submitted).trimmingCharacters(in: CharacterSet(charactersIn: "¿?？"))
        if matches(text, #"^(?:hola(?:[, ]+pip)?|你好(?:[,， ]*pip)?)$"#) { return .greeting }
        if matches(text, #"^(?:quien eres|quien es pip|你是谁|你是誰|pip是谁|pip是誰)$"#) { return .identity }
        if matches(text, #"^(?:que puedes hacer|en que puedes ayudarme|你能做什么|你能做什麼)$"#) { return .capabilities }
        if matches(text, #"^(?:como (?:registro|anoto)|如何(?:记录|記錄)|怎[么麼](?:记录|記錄))"#) { return .logging }
        return nil
    }

    static func requestsGuidance(_ submitted: String) -> Bool {
        let text = normalized(submitted)
        return matches(text, #"\b(?:debo|deberia|conviene|recomiendas|es seguro|como (?:cambio|alimento|amamanto))\b|(?:应该|應該|要不要|是否需要|怎么喂|怎麼餵|如何|安全吗|安全嗎)"#)
    }

    private static func writeGroup(_ text: String, chinese: Bool) -> [PipCareDetails]? {
        let separator = chinese
            ? #"[,，;；]\s*(?=(?:换|換|亲喂|親餵|哺乳|宝宝|寶寶|刚|剛|喝|检查|檢查|记录|記錄))|(?:然后|然後|接着|接著)"#
            : #";|\s+(?:y luego|luego|y)\s+(?=(?:cambie|cambio|tomo|bebio|mamo|amamante|revise)\b)"#
        let clauses = text.replacingOccurrences(of: separator, with: "\n", options: .regularExpression).split(separator: "\n")
        guard (2...4).contains(clauses.count) else { return nil }
        let details = clauses.compactMap { clause -> PipCareDetails? in
            guard case .log(let entries) = write(normalized(String(clause)), previous: nil, chinese: chinese),
                  entries.count == 1 else { return nil }
            return entries.first
        }
        return details.count == clauses.count ? details : nil
    }

    private static func write(_ text: String, previous: CareKind?, chinese: Bool) -> PipReply? {
        guard !isReadOnly(text), !deniesEvent(text) else { return nil }
        let correction = chinese ? #"^(?:其实是?|其實是?|更正(?:为|為)?|改成)\s*[,，:：]?\s*"# :
            #"^(?:en realidad|corrige a|correccion|cambialo a)\s*[:,]?\s*"#
        if let previous, previous == .bottle, matches(text, correction) {
            let remaining = text.replacingOccurrences(of: correction, with: "", options: .regularExpression)
            if let (amount, unit) = quantity(remaining, pattern: #"^([0-9]+(?:[.,][0-9]+)?)\s*(ml|mililitros?|毫升|fl\s*oz|onzas fluidas|液量盎司)$"#) {
                return .correct(details(.bottle, amount: amount, unit: unit))
            }
            return nil
        }
        let number = #"([0-9]+(?:[.,][0-9]+)?)\s*(ml|mililitros?|毫升|fl\s*oz|onzas fluidas|液量盎司)"#
        let bottle = chinese
            ? #"^(?:记录喂奶 奶瓶喂养 |記錄餵奶 奶瓶餵養 |(?:(?:宝宝|寶寶)?(?:刚刚|剛剛|刚|剛)?(?:喝了|喝完了|喝完|瓶喂了|瓶餵了)?\s*))"# + number + #"\s*(?:的)?(?:奶瓶|瓶奶|配方奶|母乳|奶)?$"#
            : #"^(?:(?:el bebe |mi bebe )?(?:se )?(?:tomo|bebio|termino)\s+(?:un biberon de\s+)?|(?:anota|registra)\s+(?:un biberon de\s+)?|(?:un )?biberon de\s+|registrar una toma biberon )"# + number + #"(?:\s+(?:de leche(?: materna)?|de formula|de biberon))?$"#
        if let (amount, unit) = quantity(text, pattern: bottle) {
            let milk = matches(text, #"formula|配方奶"#) ? "Formula" :
                matches(text, #"leche materna|母乳"#) ? "Breast milk" : nil
            return .log([details(.bottle, amount: amount, unit: unit, milk: milk)])
        }
        let diaperChoice = chinese ? #"^(?:记录|記錄)尿布\s+(湿|濕|脏|髒|又湿又脏|又濕又髒|检查后发现干爽|檢查後發現乾爽)$"# :
            #"^registrar un panal\s+(mojado|sucio|mojado y sucio|comprobado y seco)$"#
        if let choice = captures(text, pattern: diaperChoice)?.first {
            let wet = matches(choice, #"mojado|湿|濕"#)
            let dirty = matches(choice, #"sucio|脏|髒"#)
            return .log([details(.diaper, diaper: wet && dirty ? .both : wet ? .wet : dirty ? .dirty : .dryCheck)])
        }
        let nursingChoice = chinese ? #"^(?:记录喂奶 亲喂|記錄餵奶 親餵)(?: (左侧|左側|右侧|右側))?$"# :
            #"^registrar una toma pecho(?: (izquierdo|derecho))?$"#
        if let choice = captures(text, pattern: nursingChoice)?.first {
            let side = matches(choice, #"izquierdo|左"#) ? "left" : matches(choice, #"derecho|右"#) ? "right" : nil
            return .log([details(.nursing, side: side)])
        }
        let diaper = chinese
            ? #"^(?:(?:刚|剛)?(?:换了|換了|换|換|记录|記錄|检查了|檢查了)\s*(?:一[个個片张張])?\s*)(?:湿|濕|脏|髒|干|乾|又湿又脏|又濕又髒|有尿|有便)(?:的)?(?:尿布|尿片|纸尿裤|紙尿褲)$"#
            : #"^(?:(?:acabo de cambiar|cambie|cambio|anota|registra|revise)\s+)(?:(?:un|el)\s+)?panal\s+(?:mojado y sucio|sucio y mojado|mojado|humedo|sucio|seco)$"#
        if matches(text, diaper) {
            let wet = matches(text, #"mojado|humedo|湿|濕|有尿"#)
            let dirty = matches(text, #"sucio|脏|髒|有便"#)
            let checked = matches(text, #"^(?:revis[eé]|(?:刚|剛)?(?:检查了|檢查了))"#)
            let explicitlyChanged = matches(text, #"^(?:acabo de cambiar|cambie|cambio|(?:刚|剛)?(?:换|換))"#)
            guard (!checked || (!wet && !dirty)), !explicitlyChanged || wet || dirty else { return nil }
            return .log([details(.diaper, diaper: wet && dirty ? .both : wet ? .wet : dirty ? .dirty : .dryCheck)])
        }
        let nursing = chinese
            ? #"^(?:宝宝|寶寶)?(?:刚|剛)?(?:在)?(?:左侧|左側|左边|左邊|右侧|右側|右边|右邊)?(?:亲喂|親餵|哺乳|母乳喂养|母乳餵養)(?:了)?\s*(?:([0-9]{1,3})\s*(?:分钟|分鐘))?$"#
            : #"^(?:(?:el|mi) bebe\s+)?(?:amamante|amamant[oó]|mamo|dio el pecho)(?:\s+(?:del|de mi|en el|por el)\s+pecho\s+(?:izquierdo|derecho))?(?:\s+(?:durante|por)\s+([0-9]{1,3})\s+minutos?)?$"#
        if let fields = captures(text, pattern: nursing) {
            let side = matches(text, #"izquierdo|左"#) ? "left" : matches(text, #"derecho|右"#) ? "right" : nil
            let minutes = fields.first.flatMap(Int.init)
            guard minutes != 0 else { return nil }
            return .log([details(.nursing, side: side, nursingMinutes: minutes)])
        }
        let nap = chinese
            ? #"^(?:宝宝|寶寶)?(?:刚|剛)?(?:小睡(?:结束了|結束了)|午睡(?:结束了|結束了)|醒了[，,]?\s*(?:小睡|午睡)了?)\s*(?:([0-9]{1,3})\s*(?:分钟|分鐘))?$"#
            : #"^(?:acaba de terminar (?:una|la) siesta|acaba de despertar (?:de una|de la) siesta)(?:\s+(?:de|durante|por)\s+([0-9]{1,3})\s+minutos?)?$"#
        if let fields = captures(text, pattern: nap) {
            let minutes = fields.first.flatMap(Int.init)
            let justEnded = matches(text, #"^(?:acaba de terminar|acaba de despertar)|^(?:宝宝|寶寶)?(?:刚|剛).*(?:结束了|結束了|醒了)"#)
            guard justEnded, let minutes, minutes > 0 else { return nil }
            return .log([details(.nap, minutesAgo: minutes)])
        }
        return nil
    }

    private static func details(_ kind: CareKind, amount: Decimal? = nil, unit: BottleUnit? = nil,
                                diaper: CareEntry.Diaper? = nil, minutesAgo: Int? = nil, milk: String? = nil,
                                side: String? = nil, nursingMinutes: Int? = nil) -> PipCareDetails {
        PipCareDetails(kind: kind, amount: amount, unit: unit, diaper: diaper, minutesAgo: minutesAgo,
                       milk: milk, side: side, nursingMinutes: nursingMinutes)
    }

    private static func quantity(_ text: String, pattern: String) -> (Decimal, BottleUnit)? {
        guard let fields = captures(text, pattern: pattern), fields.count >= 2,
              !matches(fields[0], #"^[0-9]{1,3}[.,][0-9]{3}$"#),
              let amount = Decimal(string: fields[0].replacingOccurrences(of: ",", with: "."),
                                   locale: Locale(identifier: "en_US_POSIX")), amount > 0 else { return nil }
        let unit: BottleUnit = matches(fields[1], #"^(?:ml|mililitros?|毫升)$"#) ? .ml : .oz
        return (amount, unit)
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "es"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".。!！"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func captures(_ text: String, pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<result.numberOfRanges).map { index in
            Range(result.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}
