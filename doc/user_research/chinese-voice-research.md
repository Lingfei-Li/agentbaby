# Chinese voice research

## Status and scope

- Researched on December 12, 2026, by Engineering — iOS Internationalization Engineer.
- Recommend warm, everyday Chinese for Pip and clear, short wording for controls.
- Keep the approved [baby point of view](../design/first-principles.md) and [care-record rules](../product/specs.md#p0--record-correct-and-recall-care).
- Keep the user-selected name 宝宝特工队 / 寶寶特工隊.
- Treat the wording below as proposals for Design and native-language review.
- This report does not replace adopted specs or change shipped catalog values.
- The review sampled profile prompts, composer text, care actions, receipts, and capture errors; it is not a review of all 669 UI keys.

## Evidence and limits

| Source | Observed wording or guidance | Implication for this app | Limit |
| --- | --- | --- | --- |
| [Ant Design Chinese writing guide](https://ant.design/docs/spec/copywriting-cn/) | Recommends familiar words, concise sentences, consistent terms, respectful guidance, and restrained punctuation. | Remove form-like phrases and keep the next action easy to find. | General interface guidance; it does not establish an ideal baby-app voice. |
| [宝宝生活记录, developer listing in China](https://apps.apple.com/cn/app/id779656557) | Uses everyday care terms including 喂奶, 换尿布, and 便便 alongside precise feeding and sleep descriptions. | Familiar care words can carry warmth without decorating every sentence. | Developer-authored store copy; the running app was not inspected. |
| [Piyo日誌, developer listing in Taiwan](https://apps.apple.com/tw/app/piyo%E6%97%A5%E8%AA%8C-%E5%AF%B6%E5%AF%B6%E7%94%9F%E6%B4%BB%E8%A8%98%E9%8C%84%E5%92%8C%E8%82%B2%E5%85%92%E6%97%A5%E8%A8%98/id1252857347) | Uses 餵奶, 尿尿, 便便, 副食品, and 哺乳時間. | Review Traditional Chinese vocabulary separately from character conversion. | A Taiwan storefront is a language sample, not proof that every phrase is suitable for Taiwan or Hong Kong caregivers. |
| [亲宝宝 profile description in its privacy policy](https://stlib.qbb6.com/cnt0/html/app/privacy/index.html) | Describes profile fields with 宝宝的小名 and 生日. | 名字 and 生日 are useful everyday alternatives to 姓名 and 出生日期 in a friendly prompt. | This is vocabulary evidence from a policy, not a tested onboarding screen. |

- These sources show existing language patterns; they do not prove that a cuter voice improves usability or trust.
- No caregiver interviews, preference study, native-speaker sign-off, or device language review was performed.
- Do not copy competitors' medical claims, gender assumptions, or feature promises.
- Keep a brief [source record](../../sources/search_20261212_chinese_baby_copy.md) with the report.

## Current copy findings

| Pattern in the catalog | Why it needs review | Proposed direction |
| --- | --- | --- |
| 有空时，请添加我的姓名和出生日期。 | Formal nouns and the verb 添加 sound like a form submission. | Use 名字 and 生日, with a gentle question from the baby. |
| 提问或记录 | Short and understandable, but gives little sense of Pip. | Keep both asking and recording discoverable in everyday words. |
| 记录奶瓶喂养 | Precise but long for a frequent action. | Use 瓶喂 when method matters; do not collapse bottle and nursing into one label. |
| 设备端语音识别不可用。你可以打字输入照护便笺。 | Implementation terms and 照护便笺 add reading effort during a failure. | State that speech is unavailable and offer typing directly. |
| 我记录了从 %@ 到 %@ 的小睡，共 1 小时 12 分钟。 | Leads with the app's logging operation rather than the baby's recorded sleep. | Keep the same facts and save state while using natural baby framing. |
| 添加詳情、遠程、訪問 in Traditional Chinese | Character conversion alone leaves wording that needs a separate local review. | Review Taiwan and Hong Kong usage in context; do not assume one script selects a care region. |

## Proposed voice by context

| Context | Proposed approach | Example |
| --- | --- | --- |
| Pip's routine conversation | Use 我 for the baby and 你 for the caregiver when needed. | 有空时，帮我填上名字和生日，好吗？ |
| Routine warmth | Let familiar care words and a small phrase carry the warmth. | 我的小睡记好啦：08:54–10:06，共 1 小时 12 分钟。 |
| Buttons and fields | State the action or fact directly. | 填写资料、瓶喂、奶量、保存 |
| Timeline and receipts | Make the event and save state explicit. | 已保存这次瓶喂记录。 |
| Missing history | Explain what is missing without inventing what happened. | 还没有这次喂奶的记录。 |
| Errors | State the failure and useful next step without baby talk. | 这次没能保存，请重试。 |
| Urgent concerns | Use only approved, direct help wording. | Keep the reviewed help action unchanged. |

- Use a light particle such as 啦 selectively in ordinary conversation; do not append one to every sentence.
- Reserve 尿尿 and 便便 for contexts where they remain clear; keep formal terms where the record or reviewed content requires them.
- Avoid 奶奶 as a milk label because it can also mean grandmother.
- Avoid defaulting to 妈妈 or 宝妈 when addressing any caregiver.
- Avoid 乖宝宝, 不乖, and judgments about whether a caregiver is doing well.
- Avoid 么么哒, repeated exclamation marks, and forced internet slang.
- Do not claim hunger, fullness, pain, happiness, or good health from a language rewrite.
- Keep “特工队” playfulness to optional, low-risk moments; do not call a feeding target a mission or imply care is complete before it is saved.
- Warmth must not hide the difference between a draft, a saved event, and an agreed reminder.

## Proposed first copy pass

- Current values below come from the [String Catalog](../../app/AgentBaby/Localizable.xcstrings).
- Traditional Chinese proposals use Taiwan-oriented vocabulary for review; Hong Kong wording remains a separate open question.
- Keep stored names unchanged; 名字 is a label change, not a restriction to nicknames.

| Surface | Current Simplified Chinese | Proposed Simplified Chinese | Proposed Traditional Chinese | Check before adoption |
| --- | --- | --- | --- | --- |
| Optional profile prompt | 有空时，请添加我的姓名和出生日期。 | 有空时，帮我填上名字和生日，好吗？ | 有空時，幫我填上名字和生日，好嗎？ | Setup remains optional; the speaker is the baby. |
| Profile action | 添加详情 | 填写资料 | 填寫資料 | Confirm this key is used only for profile details. |
| Defer profile | 稍后 | 稍后再填 | 稍後再填 | Scope to profile; keep generic Later uses separate. |
| Composer | 提问或记录 | 想问什么，或记一笔？ | 想問什麼，或記一筆？ | Questions and care recording both remain visible. |
| Bottle action | 记录奶瓶喂养 | 记录瓶喂 | 記錄瓶餵 | The selected action still means bottle feeding only. |
| Saved entry | 记录已保存。 | 这条记录保存好啦。 | 這筆紀錄存好囉。 | Show only after storage confirms success; compare warmth in review. |
| Saved sample nap | 我记录了从 %@ 到 %@ 的小睡，共 1 小时 12 分钟。 | 我的小睡记好啦：%@–%@，共 1 小时 12 分钟。 | 我的小睡記好囉：%@–%@，共 1 小時 12 分鐘。 | Preserve both placeholders and the sample duration; use formatted duration for variable events. |
| Speech unavailable | 设备端语音识别不可用。你可以打字输入照护便笺。 | 现在无法使用语音识别，可以打字记录。 | 目前無法使用語音辨識，可以打字記錄。 | Keep the typed draft and available manual entry. |
| Save failure | 无法保存。草稿仍在。 | 这次没能保存，草稿还在。 | 這次沒能儲存，草稿還在。 | Preserve the draft claim; never imply a successful save. |

## Proposed glossary for review

| Meaning | Simplified Chinese | Traditional Chinese | Context |
| --- | --- | --- | --- |
| Baby's name | 名字 | 名字 | Friendly profile text; do not alter the saved value. |
| Birth date | 生日 | 生日 | Use complete dates where required. |
| Bottle feeding | 瓶喂 | 瓶餵 | Distinct from nursing. |
| Nursing | 亲喂 | 親餵 | Keep side and duration explicit. |
| Milk volume | 奶量 | 奶量 | Keep offered and consumed amounts separate. |
| Complementary food | 辅食 | 副食品 | Vocabulary proposal; no new food guidance. |
| Caregiver | 照护人 | 照顧者 | Use 你 in direct address where appropriate. |
| Add | 添加 | 新增 | Use a more specific verb on an action when useful. |
| Save | 保存 | 儲存 | Keep pending and successful states distinct. |
| Entry noun | 记录 | 紀錄 | Separate from the Traditional Chinese verb 記錄. |
| Diaper | 尿布 | 尿布 | Review Hong Kong preference for 尿片 before regional expansion. |

## Proposed implementation and review

- Design owns voice and contextual copy review; Product owns meaning and completion states.
- Engineering owns catalog updates, local parsing, fallbacks, and verification.
- User Research coordinates caregiver feedback and records the limits of that feedback.
- First review the high-frequency profile, Chat, care-entry, receipt, and capture-recovery surfaces.
- Split shared keys when a warmer phrase fits one context but not every use.
- Audit whether chips insert translated wording into the composer before changing them.
- Update local grammar, fixtures, and zero-write checks when a changed chip or example affects care extraction.
- Review complete Chinese sentences directly; do not approve Traditional Chinese by script conversion alone.
- Preserve English and Spanish behavior and complete translations for any newly split keys.
- Compare baseline and proposed strings in screenshots and read them aloud with Simplified and Traditional Chinese reviewers.
- Include a tired caregiver, a second caregiver, and an older family member in a later comprehension check where possible.
- Ask reviewers to identify the action, care fact, and save state before asking which wording feels warmer.
- Use the [existing voice evaluation dimensions](../../mle/pip-voice.md#rating-and-promotion) for generated replies and deterministic fallbacks.
- Require faithful facts and clear save states on every reviewed reply; warmth cannot offset a factual failure.
- Record native-language review, caregiver testing, and physical-device speech checks separately.
- Adopt final copy in [Design specs](../design/specs.md) and the [language contract](../engineering/specs-i18n.md) before or alongside implementation.

## Verification of this report

- Checked the quoted current strings against the catalog on the PR branch.
- Checked primary source pages and recorded their relevance and limits.
- Checked local document links and Markdown whitespace.
- No app copy or behavior changed in this research pass.
- Native-language sign-off and caregiver preference checks remain pending.
