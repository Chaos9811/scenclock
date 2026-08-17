// CoreDomain/MorningTemplate.swift
// 早晨模板（A6 MorningTemplateStoring 的领域模型）。
// 模板复用“到场 / 线上”两类计算所需的时长参数，避免用户每晚重复心算（PRD §2）。

import Foundation

/// 早晨模板。非法组合（如到场模板缺通勤）在构造期拒绝。
public struct MorningTemplate: Identifiable, Hashable, Sendable, Codable {
    public let id: MorningTemplateID
    public var name: String
    public var format: CommitmentFormat
    /// 洗漱、早餐、换衣等准备时长。
    public var preparation: Minutes
    /// 通勤时长。MVP 只来自用户填写（ADR-0006），不依赖 MapKit。仅到场模板。
    public var travel: Minutes?
    /// 提前到达缓冲。仅到场模板。
    public var arrivalBuffer: Minutes?
    /// 线上登录缓冲。仅线上模板。
    public var loginBuffer: Minutes?
    /// 起床缓冲（醒来到开始行动）。
    public var wakeBuffer: Minutes
    /// 系统预置模板不可删除，只可复制后修改。
    public var isBuiltIn: Bool

    /// 可失败构造：强制格式与时长字段一致。
    /// - inPerson：必须有 travel 与 arrivalBuffer，禁止 loginBuffer；
    /// - online：必须有 loginBuffer，禁止 travel / arrivalBuffer。
    public init?(
        id: MorningTemplateID,
        name: String,
        format: CommitmentFormat,
        preparation: Minutes,
        travel: Minutes? = nil,
        arrivalBuffer: Minutes? = nil,
        loginBuffer: Minutes? = nil,
        wakeBuffer: Minutes,
        isBuiltIn: Bool = false
    ) {
        switch format {
        case .inPerson:
            guard travel != nil, arrivalBuffer != nil, loginBuffer == nil else { return nil }
        case .online:
            guard loginBuffer != nil, travel == nil, arrivalBuffer == nil else { return nil }
        }
        self.id = id
        self.name = name
        self.format = format
        self.preparation = preparation
        self.travel = travel
        self.arrivalBuffer = arrivalBuffer
        self.loginBuffer = loginBuffer
        self.wakeBuffer = wakeBuffer
        self.isBuiltIn = isBuiltIn
    }
}
