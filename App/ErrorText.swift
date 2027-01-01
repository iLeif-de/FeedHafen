import SocialCore
import SwiftUI

func errorText(_ error: any Error) -> Text { Text(errorMessage(error)) }

/// The same words for the app and for Shortcuts.
func errorMessage(_ error: any Error) -> LocalizedStringResource {
    if let error = error as? AutomationError { return automationMessage(error) }
    guard let error = error as? AccountError else { return "Something went wrong." }
    return switch error {
    case .invalidInput: "Check the server name or handle."
    case .notAnAppPassword: "This is not an app password. It looks like xxxx-xxxx-xxxx-xxxx. Nothing was sent."
    case .noConnection: "No connection. Check your network and the server name."
    case .unsupportedServer: "This server does not offer a supported service."
    case .accountNotFound: "No account with this handle was found."
    case .identityNotConfirmed: "The handle could not be confirmed, so the password was not sent."
    case .rejected: "The service refused the sign-in."
    case .invalidReply: "The reply did not match this sign-in. Please try again."
    case .differentAccount: "You signed in with a different account."
    case .loginExpired: "The sign-in has expired."
    case .postNotFoundThere: "This account’s server cannot find the post."
    case .timelineUnavailable: "The service does not offer this timeline."
    case .postsNotPublic: "This server shows its posts only to people who are signed in there."
    case .postDeleted: "This post was deleted."
    case .newRightsNeeded: "The service has to allow muting and blocking first. Choose “Sign In Again…” in the menu of this account, then try again."
    case .notAllowed: "The service did not allow this."
    case .rateLimited: "Too many requests. Please wait a moment."
    case .serverProblem(let status): "The server reports a problem (\(String(status)))."
    case .pictureUnavailable: "The picture could not be loaded."
    case .storage: "The data could not be stored on this device."
    }
}

/// What went wrong while sending.
func sendMessage(_ problem: SendProblem) -> LocalizedStringResource {
    switch problem {
    case .unclear: return "The connection broke off, so it is unclear whether the post arrived. If you send it again soon and unchanged, the service should recognize it and not show it twice."
    case .refused(let words?): return "The service refused the post: \(words)"
    case .refused(nil): return "The service refused the post."
    case .unreadableImage: return "One of the pictures could not be prepared."
    case .quoteNotAllowed: return "The author does not allow this account to quote the post."
    case .notSent(let error): return "Not sent. \(String(localized: errorMessage(error)))"
    }
}

/// Why sending is not possible; nil where the window shows it anyway.
func blockerMessage(_ blocker: ComposeModel.Blocker) -> LocalizedStringResource? {
    switch blocker {
    case .empty, .preparing: return nil
    case .cardWithPictures: return "A post can have either pictures or a card."
    case .tooLong(let count): return "Too long by \(count)."
    case .warningTooLong: return "The content warning is too long."
    case .tooManyPictures(let count): return "This service accepts at most \(count) pictures."
    case .pictureNeeded: return "Pixelfed needs at least one picture."
    case .altTextTooLong: return "A picture description is too long."
    case .pollNotOffered: return "Polls are only possible at Mastodon."
    case .pollWithPictures: return "A post can have either pictures or a poll."
    case .pollIncomplete: return "A poll needs at least two different answers."
    case .pollAnswerTooLong(let count): return "An answer may have at most \(count) characters."
    case .offline: return "No connection. Sending is possible again as soon as you are online."
    case .loginNeeded: return "This account needs to sign in again."
    case .rightsMissing: return "This account was added before FeedHafen could send pictures. Sign in again under Accounts to allow it."
    case .replyNotAllowed: return "This account cannot reply to the post."
    }
}

private func automationMessage(_ error: AutomationError) -> LocalizedStringResource {
    switch error {
    case .noAccount: "Add an account in FeedHafen first."
    case .alreadyWriting: "A post is already being written in FeedHafen. Finish it first."
    case .warningNotOffered: "This service offers no content warnings. Nothing was sent."
    case .unreadablePicture(let name?): "“\(name)” is not a picture FeedHafen can read. Nothing was sent."
    case .unreadablePicture(nil): "This picture could not be read."
    case .notOffered(.language, let account): "\(account.service.name) does not know the language of a post. Nothing was sent."
    case .notOffered(.hiding, let account): "\(account.service.name) cannot cover pictures. Nothing was sent."
    case .notOffered(.visibility, let account): "\(account.service.name) does not offer this visibility here. Nothing was sent."
    case .notOffered(.replies, let account): "\(account.service.name) does not let you choose who can reply here. Nothing was sent."
    case .notOffered(.quotes, let account): "\(account.service.name) does not offer this choice of who can quote here. Nothing was sent."
    case .nothingToSearch: "Enter something to search for."
    case .noBell(.notFollowing, let account): "\(account.service.name) (\(account.handle)) has to follow this person first."
    case .noBell(.unsupported, let account): "\(account.service.name) does not offer this."
    case .noBell: "This person does not allow it."
    case .blocked(let blocker): blockerMessage(blocker) ?? "The post is empty."
    // Unlike the compose window, a shortcut starts over and would post twice.
    case .failed(.unclear): "The connection broke off, so it is unclear whether the post arrived. Look in FeedHafen before you publish it again."
    case .failed(let problem): sendMessage(problem)
    }
}
