import Foundation
import OrcatreeKit

extension AppModel {
    /// A state for the window to show with no bridge behind it. The snapshot tool draws the
    /// window from these.
    public struct Preview {
        public var request = RunRequest()
        public var doctor: Doctor?
        public var projects: [Project] = []
        public var modeList: ModeList?
        public var worktrees: [Worktree] = []
        public var notices: [String] = []
        public var detected: IssueReference?
        /// haiku's or luna's slug for the request's prompt.
        public var slug: String?
        public var phase: Phase = .idle
        public var step: Step?
        public var state: RunState?
        public var warnings: [String] = []
        public var finalJSON: String?
        public var page: Page = .plan
        public var promptFiles: [PromptFile] = []
        public var drafts: [Draft] = []
        /// The draft the editor holds.
        public var openDraft: Draft?
        /// The draft that was just saved.
        public var savedDraft: Draft?

        public init() {}
    }

    public func show(_ preview: Preview) {
        doctor = preview.doctor
        projects = preview.projects
        modeList = preview.modeList
        worktrees = preview.worktrees
        notices = preview.notices
        request = preview.request
        detected = preview.detected
        namedSlug = preview.slug.flatMap { slug in
            preview.request.project.map {
                NamedSlug(
                    prompt: preview.request.prompt.trimmed, project: $0,
                    issue: preview.request.issue.trimmed, slug: slug)
            }
        }
        phase = preview.phase
        // While a run is going, the status line describes the request it started from.
        if case .working = preview.phase { startedRequest = preview.request }
        step = preview.step
        state = preview.state
        warnings = preview.warnings
        finalJSON = preview.finalJSON
        page = preview.page
        promptFiles = preview.promptFiles
        drafts = preview.drafts
        openDraft = preview.openDraft
        savedDraft = preview.savedDraft
        isLoading = false
    }
}
