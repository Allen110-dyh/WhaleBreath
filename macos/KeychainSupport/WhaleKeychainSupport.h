#pragma once
#include <Security/Security.h>
CF_ASSUME_NONNULL_BEGIN

// Existing installations use the macOS file-based login keychain. Its access
// confirmation does not always honor LAContext.interactionNotAllowed. Callers
// serialize vault operations while the process's legacy UI flag is scoped here.
static inline OSStatus WhaleCopyWithoutKeychainUI(CFDictionaryRef query, CFTypeRef * __nullable CF_RETURNS_RETAINED result) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    Boolean previous = false;
    OSStatus status = SecKeychainGetUserInteractionAllowed(&previous);
    if (status != errSecSuccess) return status;
    if (previous) {
        status = SecKeychainSetUserInteractionAllowed(false);
        if (status != errSecSuccess) return status;
    }
    status = SecItemCopyMatching(query, result);
    if (previous) SecKeychainSetUserInteractionAllowed(true);
#pragma clang diagnostic pop
    return status;
}
CF_ASSUME_NONNULL_END
