#import <UIKit/UIKit.h>
#include <stdint.h>
#include <string.h>

static NSString *const kFBPrefsDomain       = @"com.fogonboss.idkey.prefs";
static NSString *const kFBUserIdKey         = @"fb_user_unique_id";
static NSString *const kFBActivatedKey      = @"fb_activated_key";
static NSString *const kFBExpiresAtKey      = @"fb_expires_timestamp";
static NSString *const kFBUnlockedKey       = @"fb_unlocked_state";

// Secreto privado configurado como NSTA
static NSString *const kFBSecretKey         = @"NSTA";

// PIN de administrador (solo tú) para gestionar/revocar en el dispositivo
static NSString *const kFBAdminPin          = @"9090";

// Opcional: si usas un servidor propio para validar y registrar el ID/key
static NSString *const kFBVerifyEndpoint    = @"";

static const NSTimeInterval kFBMonthSeconds = 30.0 * 24.0 * 60.0 * 60.0;

#pragma mark - SHA-256 y HMAC-SHA256 Autocontenidos

static inline uint32_t FBRotr32(uint32_t x, uint32_t n) {
    return (x >> n) | (x << (32U - n));
}

static void FBSha256(const uint8_t *data, size_t len, uint8_t out[32]) {
    static const uint32_t k[64] = {
        0x428a2f98U, 0x71374491U, 0xb5c0fbcfU, 0xe9b5dba5U, 0x3956c25bU, 0x59f111f1U, 0x923f82a4U, 0xab1c5ed5U,
        0xd807aa98U, 0x12835b01U, 0x243185beU, 0x550c7dc3U, 0x72be5d74U, 0x80deb1feU, 0x9bdc06a7U, 0xc19bf174U,
        0xe49b69c1U, 0xefbe4786U, 0x0fc19dc6U, 0x240ca1ccU, 0x2de92c6fU, 0x4a7484aaU, 0x5cb0a9dcU, 0x76f988daU,
        0x983e5152U, 0xa831c66dU, 0xb00327c8U, 0xbf597fc7U, 0xc6e00bf3U, 0xd5a79147U, 0x06ca6351U, 0x14292967U,
        0x27b70a85U, 0x2e1b2138U, 0x4d2c6dfcU, 0x53380d13U, 0x650a7354U, 0x766a0abbU, 0x81c2c92eU, 0x92722c85U,
        0
