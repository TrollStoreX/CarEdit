//
//  CUIStructuredThemeStore.h
//  Santander
//
//  Created by Serena on 26/09/2022
//
	

#ifndef CUIStructuredThemeStore_h
#define CUIStructuredThemeStore_h
#include "CUIThemeRendition.h"

@class CUICommonAssetStorage;

@interface CUIStructuredThemeStore : NSObject
- (NSData *)convertRenditionKeyToKeyData:(const struct renditionkeytoken *)arg1;

/// The storage backing this theme store (read-only view of the .car).
- (CUICommonAssetStorage *)store;

/// APPEARANCEKEYS lookups. The kit only calls these when the runtime responds.
- (NSDictionary *)appearances;
- (unsigned short)appearanceIdentifierForName:(NSString *)arg1;
- (NSString *)nameForAppearanceIdentifier:(unsigned short)arg1;
@end

#endif /* CUIStructuredThemeStore_h */
