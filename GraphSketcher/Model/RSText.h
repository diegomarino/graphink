// Copyright 2003-2013 Omni Development, Inc.  All rights reserved.
//
// This software may only be used and reproduced according to the
// terms in the file OmniSourceLicense.html, which should be
// distributed with this project and can also be found at
// <http://www.omnigroup.com/developer/sourcecode/sourcelicense/>.

#import <OmniFoundation/OFObject.h>
#import <Availability.h>

@class OUITextLayout;
@class OFXMLElement;
@class NSColor;
@class OAFontDescriptor;

extern NSDictionary *RSTextAttributesMake(OAFontDescriptor *fontDescriptor, NSColor *color);
extern const CGSize RSTextLayoutContraints;

// Text read with a font family that isn't installed is shown in another font, and keeps a record of the
// requested font under OSRequestedFontAttributeName (OmniStyle) so that saving writes that family back.
// Returns the family that a run with these attributes asks for while it is shown in another font, else nil
// (an installed family, or a run whose font has since been changed).
extern NSString * const OSRequestedFontAttributeName;
extern NSString *RSMissingFontFamily(NSDictionary *textAttributes);
// The font such a run asks for (its family, weight and traits), under the same conditions, else nil.
extern OAFontDescriptor *RSRequestedFontDescriptor(NSDictionary *textAttributes);

@interface RSText : OFObject
{
@private
    OFXMLElement *_originalXML;
    NSMutableAttributedString *_attributedString;
#if defined(TARGET_OS_IPHONE) && TARGET_OS_IPHONE
    CGFloat _effectiveScale;
    OUITextLayout *_textLayout;
#endif
    
    CGSize _cachedSize;
}

- initWithString:(NSString *)string;
- initWithAttributedString:(NSAttributedString *)attributedString;

#if defined(TARGET_OS_IPHONE) && TARGET_OS_IPHONE
- (void)useEffectiveScale:(CGFloat)effectiveScale;
#endif


@property(readonly,nonatomic) NSUInteger length;
@property(copy,nonatomic) NSString *stringValue;
@property(copy,nonatomic) NSAttributedString *attributedString;

- (id)attributeForKey:(NSString *)name;
- (void)setAttribute:(id)value forKey:(NSString *)key;

@property(copy,nonatomic) NSColor *color;
@property(assign,nonatomic) CGFloat fontSize;
@property(copy,nonatomic) OAFontDescriptor *fontDescriptor;

- (CGSize)size;
- (void)resetSizeCache;

- (void)drawAtPoint:(CGPoint)pt baselineRotatedByDegrees:(CGFloat)degrees;

@end

