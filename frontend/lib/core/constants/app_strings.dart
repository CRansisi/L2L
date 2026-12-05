abstract final class AppStrings {
  static const appName = 'Link To Lanka';
  static const createAccount = 'Create account';
  static const createAccountTitle = 'Create your account';
  static const verifyNumber = 'Verify your number';
  static const enterCode = 'Enter the 6-digit code';
  static const resendCode = 'Resend code';
  static const countryCode = '+94';
  static const editDetails = 'Edit details';
  static const contactsPermissionTitle = 'Find people you know';
  static const contactsPermissionBody =
      'Allow contacts access to find people who use Link To Lanka.';
  static const allow = 'Allow';
  static const allowAccess = 'Allow access';
  static const notNow = 'Not now';
  static const home = 'Link To Lanka';
  static const settings = 'Settings';
  static const contacts = 'Contacts';
  static const search = 'Search';
  static const all = 'All';
  static const unread = 'Unread';
  static const favourites = 'Favourites';
  static const groups = 'Groups';
  static const noChats = 'No chats yet. Tap the button to start one.';
  static const noMessages = 'No messages yet.';
  static const noContacts = 'No contacts to show yet.';
  static const contactsDenied = 'Allow contacts access to see your contacts.';
  static const name = 'Name';
  static const phoneNumber = 'Phone number';
  static const preferredLanguage = 'Preferred language';
  static const profilePhoto = 'Profile photo';
  static const changePhoto = 'Change photo';
  static const removePhoto = 'Remove photo';
  static const account = 'Account';
  static const chatHistory = 'Chat history';
  static const notifications = 'Notifications';
  static const storage = 'Storage';
  static const save = 'Save';
  static const logOut = 'Log out';
  static const cancel = 'Cancel';
  static const confirm = 'Confirm';
  static const logOutConfirm = 'Are you sure you want to log out?';
  static const contactsAccess = 'Contacts access';
  static const showOriginalByDefault = 'Show original text by default';
  static const clearAllChats = 'Clear all chats';
  static const clearChatsConfirm = 'Tap again to clear all chats.';
  static const messageNotifications = 'Message notifications';
  static const notificationSound = 'Sound';
  static const translatedPreview = 'Translated preview';
  static const totalUsed = 'Total used';
  static const clear = 'Clear';
  static const noStorage = 'No chats are using storage yet.';
  static const showOriginal = 'Show original';
  static const hideOriginal = 'Hide original';
  static const uncertainTranslation = 'Uncertain translation';
  static const translationFailed = 'Translation failed';
  static const typing = 'Typing';
  static const translatedFrom = 'Translated from {language}';
  static const messagesShownIn = 'Messages are shown in {language} automatically.';
  static const messageHint = 'Message';
  static const comingSoon = 'Coming soon';
  static const translationHistory = 'Translation history';
  static const voiceInput = 'Voice input';
  static const shareTranslation = 'Share translation';
  static const noResults = 'No results found.';
  static const invalidName = 'Enter your name.';
  static const invalidPhone = 'Enter a valid 9-digit phone number.';
  static const invalidOtp = 'Enter all 6 digits.';
  static const requiredField = 'This field is required.';
  static const permissionError = 'Contacts permission could not be requested.';
  static const photoError = 'The photo could not be selected.';
  static const firstName = 'Please enter your name';
  static const languageLabel = 'Language';
  static const send = 'Send';
  static const clearSearch = 'Clear search';
  static const otpHelp =
      'Enter the verification code sent to your phone number.';
  static const verificationPlaceholder =
      'Verification will be connected later.';
  static const errorTitle = 'Something went wrong.';
  static const usedAmount = '0 MB';
  static const chatsCleared = 'All chats cleared.';
  static const saved = 'Changes saved.';
  static const messageCharacterCountLabel = '{current} of {maximum} characters';
  static const messageCountLabel = '{current}/{maximum}';
  static const favorite = 'Add to favourites';
  static const removeFavorite = 'Remove from favourites';
  static const profile = 'Profile';
  static const usedSpace = 'Used space';
  static const verify = 'Verify';
  static const noOriginalAvailable = 'Original text is unavailable.';
  static const tagline = 'Different Languages. One Conversation.';
  static const translating = 'Translating…';
  static const retry = 'Retry';
  static const notSent = 'Not sent. Tap to retry.';
  static const reply = 'Reply';
  static const replyingTo = 'Replying to';
  static const reportTranslation = 'Report translation';
  static const feedbackThanks = 'Thanks for your feedback.';
  static const correctedTranslation = 'Suggested correction (optional)';
  static const loadEarlier = 'Load earlier messages';
  static const newGroup = 'New group';
  static const groupName = 'Group name';
  static const createGroup = 'Create group';
  static const groupInfo = 'Group info';
  static const addMembers = 'Add members';
  static const makeAdmin = 'Make admin';
  static const removeAdmin = 'Remove admin';
  static const removeMember = 'Remove from group';
  static const leaveGroup = 'Leave group';
  static const messageDeleted = 'This message was deleted.';
  static const aiNotice = 'Messages are processed by external AI services (Google Gemini) to translate them. Link To Lanka is not end-to-end encrypted.';
  static const actionFailed = 'Something went wrong. Please try again.';
  static const codeInvalid = 'That code is not valid. Try again.';
  static const otpSendFailed = 'Could not send the code. Check your connection.';
  static const voiceRecordTooltip = 'Record voice snippet';
  static const voiceStopTooltip = 'Stop recording';
  static const voiceListening = 'Listening…';
  static const voiceProcessing = 'Transcribing & translating…';
  static const voiceSpokenLabel = 'Heard';
  static const voiceMeaningLabel = 'Meaning check';
  static const voiceTranslationLabel = 'Translation';
  static const voiceConfirmExact = 'Yep, exactly';
  static const voiceEdit = 'Edit';
  static const voiceDoneEditing = 'Done';
  static const voiceCheckAgain = 'Check again';
  static const voiceUnclearDefault =
      'Audio sounded unclear or noisy. Please try again.';
  static const voiceMicDenied =
      'Microphone permission is needed to record voice snippets.';
  static const voiceAvailableInChat = 'Available in chat composer';

  static String messageCharacterCount(int current, int maximum) =>
      messageCharacterCountLabel
          .replaceFirst('{current}', '$current')
          .replaceFirst('{maximum}', '$maximum');

  static String messageCount(int current, int maximum) => messageCountLabel
      .replaceFirst('{current}', '$current')
      .replaceFirst('{maximum}', '$maximum');

  static String resendCountdown(int seconds) =>
      '$resendCode ($seconds s)';
}
