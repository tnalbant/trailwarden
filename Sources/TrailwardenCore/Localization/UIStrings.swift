// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 tnalbant

import Foundation

/// Every user-visible string in the interface, as a semantic key.
///
/// The English text is the reference: a translation table that misses a key
/// falls back to English rather than showing a raw identifier, and the tests
/// assert that no table misses one.
public enum UIString: String, CaseIterable, Sendable {
    /// Scope and time
    case today, last7Days, last30Days, allTime, allSessions, scope, projects
    /// The noun that turns a bare id in the window row into a readable selection
    case labelSession
    /// Placeholder in the search field (was hardcoded Turkish)
    case searchPlaceholder
    /// The one network call, made only when the reader asks for it
    case checkUpdates, checkingUpdates, upToDate, updateAvailable, updateCheckFailed, releaseNotes
    /// Windows and panels
    case windowRules, windowUsage, windowSettings, openDashboard, recentSessions
    /// Activity feed — what the agent did, not how many rows the database holds
    case whatHappened, nothingRiskyToday, todayFeed, timelineTab, messagesToday
    /// Recovery from a filter combination that matches nothing
    case clearFilters
    /// Short range labels: a popup button cannot hold "Last 30 days" next to four
    /// other filters and a search field.
    case rangeDay, rangeWeek, rangeMonth, rangeAll
    // Counts
    case events, event, findings, sessions, eventCount, sessionCritical
    case projectMeta, liveCount, liveTooltip, eventsRatio
    /// Session sidebar: the fallback title and the day groups
    /// A transcript the agent deleted: the sidebar badge and the reason resume is off
    case sourceDeleted, resumeSourceDeleted
    /// How a session ran: sidebar badge, its spoken form, and the Insights share line
    case modeUnattended, modeSandbox, modeAuto, modeAccessibility, modeUnattendedShare
    /// The suggested deny list: heading and the line saying it is only text
    case denySuggestTitle, denySuggestHint
    case untitledSession, groupToday, groupYesterday, groupThisWeek, groupOlder
    // Empty states
    case noDataYet, noSessionsFound, noSessionSelected, noEventsInRange, noEventsHint
    case pickEvent, pickEventHint, loadMore
    // Scanning
    case scanning, scanningProgress, rescan, scan, startScan, filesCount
    // Severity
    case severityCritical, severityWarning, severityInfo
    // Event detail
    /// Plain verbs for what an event did
    case verbRan, verbResult, verbEdited, verbWrote, verbRead, verbSearched, verbSaid, verbThought, verbOther
    case labelCommand, labelText, labelDiff, labelPaths, labelRaw
    case resumeSession, copy, copied, whyFlagged, whatNow, copyCommandAccessibility
    // Allow sheet and allowance list
    case allowEllipsis, allowHint, allowSheetTitle, allowScopeLabel, allowPatternLabel, allowPatternHint
    case scopeCommand, scopeProject, scopePattern, scopeEverywhere
    case kindCommand, kindProject, kindPattern, kindEverywhere, allowEverywhereValue
    case allowDurationLabel, durationOneDay, durationThirtyDays, durationForever, allowForeverRemaining
    case scopeEditLabel, scopeEditPattern, scopeEditEverywhere, scopeEditApply
    case allowConfirm, cancel, allowedBadge, allowedAccessibility
    // Rules
    case rulesIntro, disableRule, enableRule, ruleHits, ruleMatchesAll, ruleTool
    case mutedRules, noMutes, removeMute, daysLeft, muteExpired, reapplying, reapply
    // Filters
    case allAgents, onlyFindings, rawStream, showCountersHint
    // Settings
    case appearance, appearanceAutomatic, appearanceLight, appearanceDark, appearanceHint
    case textSizeSection, textSizeStandard, textSizeLarge, textSizeLarger
    case themeSection, themePaper, themeMacOS
    case technicalDetailsToggle, technicalDetailsHint, ruleExamplesMatch, ruleExamplesIgnore
    case outsideProject, genericError, coverageGap, toolCallStall
    /// "Copy with explanation": a warning as text for an AI assistant
    case explainTitleOne, explainTitleMany, explainWhat, explainRule, explainWhy, explainResult, explainAgent
    case explainFolder, explainFile, explainFound, explainSteps, explainQuestionLabel
    case explainQuestionOne, explainQuestionMany, explainLeftOut
    case copyExplanation, copyAllExplanations, copyExplanationHint
    /// The kind of a warning, so 35 headlines read as six groups
    case familyDeletion, familySecrets, familySoftware, familySystem, familyAgents, familyOnline
    case familyOther, familyAll, familyFilterHint, explainFamily
    /// R36's message when the agent was told to continue after the reader
    /// dismissed its question
    case continuedAfterDismissal
    /// Spoken names for controls that show no visible label
    case rangePickerLabel, agentPickerLabel, severityPickerLabel, languagePickerLabel
    case exportFormatLabel, updateSchedulePickerLabel, liveThresholdLabel, selected
    case languageSection, languageSystem, languageHint
    case scannedDirs, dirsHint, retention, retentionKeep, retentionForever, retentionOneYear,
         retentionNinetyDays, cleanupNow, retentionHint
    case archiveToggle, archiveUsed, showArchiveInFinder, showCopyInFinder
    case exportSection, exportAction, exportRange, exportHint
    case privacySection, privacyText, privacyBadge, settingsVersion
    // Usage
    case usageSummary, dailyTokens, noTokenData, token, byAgent, processedTokens
    case counterCount, noCounterData, usageNote
    case byModel, apiEquivalent, estimatedCost, priceUnknown, priceFree, unpricedNote, priceNote,
         priceFileError, noteTitle
    /// Settings › Prices: the reader's own prices and the manual list update
    case pricesSection, priceListBuiltIn, priceListDownloaded, checkPrices, checkingPrices
    case pricesUpdated, pricesCurrent, pricesCheckFailed, pricesStale, pricesHint
    case priceModel, priceInput, priceOutput, priceCacheRead, priceCacheWrite, priceFreeToggle
    case priceSave, priceReset, priceSourceBuiltIn, priceSourcePublished, priceSourceUser
    case addModel, addModelPlaceholder, noPriceModels, priceSaveFailed
    case preparingIndex, preparingIndexDetail, readingRecords
    case pricesWindow, editPrices, pricesSummary, searchModels, onlyUnpriced, noPriceMatches
    // Status line
    case statusError, statusPrune, statusPruneFailed
    case statusExport, statusExportFailed
    // Onboarding
    case onboardingTitle, onboardingPrivacy, onboardingNotifications
    // Small words
    case axisDay, quit, missingFolder
    // Live guard
    case sections
    case liveGuard, liveGuardHint, liveOn, liveNotifyFor, liveCriticalOnly, liveWarnAndCritical
    case liveNotificationsDenied, liveMoreFindings, liveAllowNotifications, liveOpenNotificationSettings
    case liveNotificationsAllowed
    // Launch at login
    case loginItemTitle, loginItemOn, loginItemOff, loginItemNeedsApproval, loginItemOpenSettings
    case loginItemFailed, guardOffBanner, guardOffAction
    // Report card
    case windowReport, reportTitle, reportWork, reportCommands, reportEdits, reportReads, reportFilesChanged
    case reportWorthALook, reportNoFindings, reportByAgent, reportHotFiles, reportRules, reportCopySummary
    case chartTokensByAgent, chartCostByAgent, chartRulesBySeverity, showAllCount, showLess,
         chartNoPricedUsage, chartNoDataPeriod,
         inboxFilterActive, inboxFilterClear, tileOpenHelp, tileOpenHint,
         inboxEmptyCritical, inboxEmptyWarning, noteHint
    case reportSummaryHint, reportEmpty, reportShareTitle, reportShareTitleAll, reportShareFiles,
         reportShareFindings
    case reportShareFooter, reportOpen
    // File history in the detail pane
    case whoTouched, whoNone
    // Last interface strings that were hardcoded
    case eventsNone, range90Days, touchChanged, touchRead, touchNamed
    case tokenInput, tokenCacheRead, tokenCacheWrite, tokenOutput, tokenReasoning, activeDays
    // Scheduled update check
    case updateSchedule, updateScheduleNever, updateScheduleWeekly, updateScheduleMonthly
    case updateScheduleHint, updateLastChecked, updateNeverChecked, updateNotificationTitle
    // Inbox
    case inboxTab, inboxActivityHeading, inboxEmpty, inboxWaiting, inboxBacklogTitle, inboxBacklogTitleOne
    case inboxMarkAllReviewed, inboxShowThem, inboxReviewed, inboxExpectedHere, inboxFalseAlarm
    case inboxOpen, inboxLine
    // Claude Code cleanup notice
    case cleanupNoticeOne, cleanupNoticeMany, cleanupKeepCopies
    /// Search from anywhere: the palette
    case paletteMenuItem, palettePlaceholder, paletteHintTitle, paletteHintSince, paletteFilterKeys
    case paletteNoResults, paletteResume, paletteOpen
    // For your agents (MCP setup)
    case agentsSection, agentsHint, agentsNoServer, agentsCopy, agentsCopied, agentsConfigAt
    // Changes and why
    case changeWhy, changePrompt, changeExplanation, changedFiles, changedFileEdits, changedFileEditOne
    // Outside the project folder
    case sideEffectsTitle, sideEffectLaunchItem, sideEffectCron, sideEffectShellStartup
    case sideEffectSecretsFolder, sideEffectAgentSettings, sideEffectGlobalInstall, sideEffectDeleteOutside
    // Conversation view
    case turnYou, turnAgent, turnNoPrompt, turnActions, turnActionOne, turnCommands, turnCommandOne
    case turnReads, turnReadOne, turnFindings, turnFindingOne, turnExpand, turnCollapse
    case turnsCapped, turnsLoadEarlier
    // Session-ended summary
    case sessionEndedTitle, sessionEndedFiles, sessionEndedFileOne, sessionEndedWarnings
    case sessionEndedWarningOne, sessionEndedCriticals, sessionEndedCriticalOne, sessionEndedCost
    case sessionSummaryToggle, sessionSummaryHint
    // Quota and cost
    case insightsTab, sessionsTab, reportTitleAll, usageSummaryAll
    case quotaTitle, quotaFromTranscripts, quotaPrimary, quotaSecondary, quotaLimitReached
    case quotaUsedPercent, quotaResets, quotaWasReset, quotaAsOf, quotaHitsWeek, quotaHitOnceWeek,
         costByProject
    case quotaPanelSetting, quotaPanelLine
    // Clarity pass: rules tab and insights wording
    case mutedRulesHint, reapplyingHint, ruleLastChecked, ruleCheckMore, mutedSince
    case modeUnattendedInfo, modeInfoLabel
    // Clarity pass: outside the project and deny suggestions
    case sideEffectsHint, sideEffectLaunchItemWhy, sideEffectCronWhy, sideEffectShellStartupWhy
    case sideEffectSecretsFolderWhy, sideEffectAgentSettingsWhy, sideEffectGlobalInstallWhy
    case denySuggestBroad, outsideFirstLook, outsideExpanded, outsideCollapsed, outsideToggleHint
    case denySuggestFromOne, sessionCriticalOne
    case sideEffectDeleteOutsideWhy, denySuggestWhy, denySuggestFrom, denySuggestHowTitle, denySuggestHowSteps
    // A count of one (see `UIString.singular`)
    case inboxWaitingOne, messagesTodayOne, eventCountOne, ruleHitsOne, filesCountOne
    case daysLeftOne, activeDaysOne, liveMoreFindingsOne, counterCountOne, reportShareFilesOne
    // Counted phrases for strings with more than one count
    case countSessions, countSessionsOne, countProjects, countProjectsOne, countToolCalls, countToolCallsOne
    case countModels, countModelsOne, countOwnPrices, countOwnPricesOne, countRecords, countRecordsOne
    case fromModels, fromModelsOne
    // Menu bar panel: running sessions and the update check's inline result
    case liveCountOne, liveCountHint, updateInlineUpToDate, updateInlineAvailable, updateInlineFailed
    // Remaining allowance, asked from the services
    case balanceTitle, balanceOnClick, balanceAsk, balanceAsking, balanceNotAsked
    case balanceAccount, balancePlan, balanceLeft, balanceRunsOut
    case balanceBadKey, balanceNoAccess, balanceUnreachable, balanceUnreadable
    case balanceKeychainFailed, balanceKeyInvalid
    case balanceHint, balanceService, balanceKey, balanceKeySaved
    case balanceSaveKey, balanceDeleteKey, balanceKeyPage
}

public enum UITranslations {}
