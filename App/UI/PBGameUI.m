
#import "PBGameUI.h"
#import "PBGameHUD.h"
#import "PBTablePresentation.h"
#import <ImageIO/ImageIO.h>

static CGImageRef PBCreateImageAtURL(NSURL *url) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    NSCAssert(source, @"Could not read UI artwork: %@", url);
    if (!source) return NULL;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    NSCAssert(image, @"Could not decode UI artwork: %@", url);
    return image;
}

static SKTexture *PBTextureAtURL(NSURL *url) {
    CGImageRef image = PBCreateImageAtURL(url);
    if (!image) return nil;
    SKTexture *texture = [SKTexture textureWithCGImage:image];
    CGImageRelease(image);
    return texture;
}

/// A crop shares its parent's pixels, and on iOS a texture made from one can show the whole
/// parent. Drawing it into its own bitmap leaves nothing to share. Caller releases.
static CGImageRef PBCreateIndependentCrop(CGImageRef image, CGRect rect) CF_RETURNS_RETAINED;
static CGImageRef PBCreateIndependentCrop(CGImageRef image, CGRect rect) {
    CGImageRef crop = CGImageCreateWithImageInRect(image, rect);
    size_t width = CGImageGetWidth(crop), height = CGImageGetHeight(crop);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), crop);
    CGImageRef copy = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGImageRelease(crop);
    return copy;
}

static SKColor *PBInk(void) { return [SKColor colorWithRed:0.035 green:0.075 blue:0.10 alpha:1]; }
static SKColor *PBIvory(void) { return [SKColor colorWithRed:0.95 green:0.88 blue:0.73 alpha:1]; }
static SKColor *PBBrass(void) { return [SKColor colorWithRed:0.65 green:0.49 blue:0.28 alpha:1]; }
static SKColor *PBMuted(void) { return [SKColor colorWithRed:0.49 green:0.59 blue:0.60 alpha:1]; }
static SKColor *PBRed(void) { return [SKColor colorWithRed:0.88 green:0.23 blue:0.14 alpha:1]; }

/// A CoreGraphics path as a sprite, its fill and stroke drawn into a texture.
static SKSpriteNode *PBPathSprite(CGPathRef path, CGSize size, SKColor *fill, SKColor *stroke, CGFloat lineWidth) {
    const CGFloat scale = 3;
    size_t width = (size_t)ceil(size.width * scale), height = (size_t)ceil(size.height * scale);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, width, height, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextScaleCTM(c, scale, scale);
    CGContextTranslateCTM(c, size.width * .5, size.height * .5);
    CGContextAddPath(c, path);
    if (fill) { CGContextSetFillColorWithColor(c, fill.CGColor); CGContextDrawPath(c, kCGPathFill); }
    CGContextAddPath(c, path);
    if (stroke && lineWidth > 0) { CGContextSetStrokeColorWithColor(c, stroke.CGColor); CGContextSetLineWidth(c, lineWidth); CGContextSetLineJoin(c, kCGLineJoinRound); CGContextDrawPath(c, kCGPathStroke); }
    CGImageRef image = CGBitmapContextCreateImage(c);
    SKSpriteNode *sprite = [SKSpriteNode spriteNodeWithTexture:[SKTexture textureWithCGImage:image] size:size];
    CGImageRelease(image);
    CGContextRelease(c);
    return sprite;
}

static SKSpriteNode *PBStar(CGFloat radius, CGPoint position, BOOL earned) {
    CGMutablePathRef path = CGPathCreateMutable();
    for (int i = 0; i < 10; i++) {
        CGFloat r = i % 2 ? radius * 0.42 : radius, a = M_PI_2 + i * M_PI / 5;
        if (i == 0) CGPathMoveToPoint(path, NULL, r * cos(a), r * sin(a));
        else CGPathAddLineToPoint(path, NULL, r * cos(a), r * sin(a));
    }
    CGPathCloseSubpath(path);
    SKSpriteNode *star = PBPathSprite(path, CGSizeMake(radius * 2 + 4, radius * 2 + 4), earned ? [SKColor colorWithRed:1.0 green:0.76 blue:0.28 alpha:1] : [PBInk() colorWithAlphaComponent:0.9], PBBrass(), 0.8);
    CGPathRelease(path);
    star.position = position;
    return star;
}

static NSString *PBScoreString(int64_t score) {
    static NSNumberFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSNumberFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US"];
        formatter.numberStyle = NSNumberFormatterDecimalStyle;
    });
    return [formatter stringFromNumber:@(score)];
}

/// Nine textured quads give the SpriteKit overlay explicit, fixed cap geometry.
@interface PBNineSliceFace : SKNode
- (instancetype)initWithStates:(NSArray<SKTexture *> *)states insets:(NSArray<NSNumber *> *)insets size:(CGSize)size;
- (void)setState:(NSUInteger)state;
@end

@implementation PBNineSliceFace {
    NSArray<SKSpriteNode *> *_patches;
    NSArray<NSArray<SKTexture *> *> *_statePatches;
}

- (instancetype)initWithStates:(NSArray<SKTexture *> *)states insets:(NSArray<NSNumber *> *)insets size:(CGSize)size {
    if ((self = [super init])) {
        CGSize source = states[0].size;
        CGFloat sx[] = {0, insets[0].doubleValue, source.width - insets[2].doubleValue, source.width};
        CGFloat sy[] = {0, insets[1].doubleValue, source.height - insets[3].doubleValue, source.height};
        CGFloat scale = size.height / source.height;
        CGFloat dx[] = {-size.width / 2, -size.width / 2 + sx[1] * scale,
                        size.width / 2 - (source.width - sx[2]) * scale, size.width / 2};
        CGFloat dy[] = {-size.height / 2, -size.height / 2 + sy[1] * scale,
                        size.height / 2 - (source.height - sy[2]) * scale, size.height / 2};
        NSAssert(sx[1] < sx[2] && sy[1] < sy[2] && dx[1] <= dx[2] && dy[1] <= dy[2], @"Invalid nine-slice caps");
        NSMutableArray *statePatches = [NSMutableArray array];
        for (SKTexture *texture in states) {
            NSMutableArray *patches = [NSMutableArray array];
            for (NSInteger row = 0; row < 3; row++) for (NSInteger column = 0; column < 3; column++) {
                CGRect rect = CGRectMake(sx[column] / source.width, sy[row] / source.height,
                                         (sx[column + 1] - sx[column]) / source.width,
                                         (sy[row + 1] - sy[row]) / source.height);
                [patches addObject:[SKTexture textureWithRect:rect inTexture:texture]];
            }
            [statePatches addObject:patches];
        }
        _statePatches = statePatches;
        NSMutableArray *patches = [NSMutableArray array];
        for (NSInteger row = 0; row < 3; row++) for (NSInteger column = 0; column < 3; column++) {
            SKSpriteNode *patch = [SKSpriteNode spriteNodeWithTexture:_statePatches[0][row * 3 + column]
                size:CGSizeMake(dx[column + 1] - dx[column], dy[row + 1] - dy[row])];
            patch.position = CGPointMake((dx[column] + dx[column + 1]) * 0.5, (dy[row] + dy[row + 1]) * 0.5);
            [self addChild:patch];
            [patches addObject:patch];
        }
        _patches = patches;
    }
    return self;
}

- (void)setState:(NSUInteger)state {
    for (NSUInteger i = 0; i < _patches.count; i++) _patches[i].texture = _statePatches[state][i];
}
@end

@interface PBUIKey : SKNode
@property (nonatomic) PBUIAction action;
@property (nonatomic, strong) SKSpriteNode *face;
@property (nonatomic, strong) PBNineSliceFace *slicedFace;
@property (nonatomic, copy) NSArray<SKTexture *> *states;
@property (nonatomic) CGRect hitRect;
@property (nonatomic) BOOL enabled, selected, pressed;
@property (nonatomic) NSInteger tag;
- (void)refresh;
@end

@implementation PBUIKey
- (void)refresh {
    PBGameUI *ui = (PBGameUI *)self.scene;
    if ([ui isKindOfClass:PBGameUI.class] && ![ui onRenderThread]) {
        [ui applyChange:^{ [self refresh]; }];
        return;
    }
    NSUInteger state = !self.enabled ? 4 : self.pressed ? 2 : self.selected ? 1 : 0;
    if (self.slicedFace) [self.slicedFace setState:state];
    else self.face.texture = self.states[state];
}
@end

/// One frame-stepped effect sprite. The game's frame drives it rather than SKActions, so the
/// software preview can capture the same motion by stepping the scene.
@interface PBParticle : SKSpriteNode
@property (nonatomic) CGVector velocity;
/// Downward acceleration, and the fraction of speed lost per second.
@property (nonatomic) CGFloat gravity, drag, spin, life, age;
/// Scale eases out from scale0 to scale1 over the first `growth` of the life.
@property (nonatomic) CGFloat scale0, scale1, growth;
/// Alpha holds at alpha0 for the first `hold` of the life, then fades out.
@property (nonatomic) CGFloat alpha0, hold;
@end

@implementation PBParticle
- (BOOL)step:(CGFloat)dt {
    _age += dt;
    CGFloat t = MIN(_age / _life, 1);
    if (t >= 1) return NO;
    CGFloat damping = exp(-_drag * dt);
    _velocity = CGVectorMake(_velocity.dx * damping, _velocity.dy * damping - _gravity * dt);
    self.position = CGPointMake(self.position.x + _velocity.dx * dt, self.position.y + _velocity.dy * dt);
    self.zRotation += _spin * dt;
    CGFloat g = _growth > 0 ? MIN(t / _growth, 1) : 1;
    [self setScale:_scale0 + (_scale1 - _scale0) * (1 - (1 - g) * (1 - g))];
    CGFloat fade = _hold < 1 ? MAX(0, (t - _hold) / (1 - _hold)) : 0;
    self.alpha = _alpha0 * (1 - fade) * (1 - fade);
    return YES;
}
@end

@implementation PBGameUI {
    BOOL _popupShown;
    SKNode *_root, *_menu;
    SKTexture *_titleArt;
    NSDictionary<NSString *, NSArray<SKTexture *> *> *_textures;
    NSDictionary<NSString *, NSArray<NSNumber *> *> *_nineSliceInsets;
    NSMutableArray<PBUIKey *> *_keys;
    NSMapTable<id, PBUIKey *> *_pressedKeys;
    NSHashTable<id> *_capturedPointers;
    CGFloat _logicalHeight, _topInset, _bottomInset;
    CGSize _inputViewSize;
    int64_t _score, _best;
    PBGameHUD *_hud;
    SKNode *_effects;
    NSBundle *_bundle;
    NSMutableDictionary<NSString *, id> *_particleTextures;
    NSTimeInterval _lastFrame;
    NSString *_message;
    NSInteger _ball, _ballCount, _levelPage;
    NSRecursiveLock *_changesLock;
    NSMutableArray<dispatch_block_t> *_changes;
    BOOL _applyingChanges;
}

static const NSInteger kLevelsPerPage = 12;

- (instancetype)initWithBundle:(NSBundle *)bundle {
    if ((self = [super initWithSize:CGSizeMake(402, 874)])) {
        [PBGameHUD registerFontsInBundle:bundle];
        self.backgroundColor = SKColor.clearColor;
        self.scaleMode = SKSceneScaleModeResizeFill;
        self.userInteractionEnabled = NO;
        _skinName = @"Orbital";
        _tableName = @"Aurora";
        _soundEnabled = _hapticsEnabled = YES;
        _ballCount = 3;
        _messageColor = [SKColor colorWithRed:1 green:0.55 blue:0.13 alpha:1];
        _logicalHeight = 874;
        _inputViewSize = CGSizeMake(402, 874);
        _keys = [NSMutableArray array];
        _changesLock = [NSRecursiveLock new];
        _changes = [NSMutableArray array];
        _pressedKeys = [NSMapTable strongToStrongObjectsMapTable];
        _capturedPointers = [NSHashTable hashTableWithOptions:NSHashTableStrongMemory];
        _root = [SKNode node];
        [self addChild:_root];
        _bundle = bundle;
        _particleTextures = [NSMutableDictionary dictionary];
        _effects = [SKNode node];
        _effects.name = @"effects";
        _effects.zPosition = 40;
        NSURL *atlasURL = [bundle URLForResource:@"controls" withExtension:@"png" subdirectory:@"GameData/UI"];
        NSURL *layoutURL = [bundle URLForResource:@"controls" withExtension:@"json" subdirectory:@"GameData/UI"];
        NSURL *titleURL = [bundle URLForResource:@"title-art" withExtension:@"png" subdirectory:@"GameData/UI"];
        NSAssert(atlasURL && layoutURL && titleURL, @"Missing custom UI artwork");
        CGImageRef atlasPixels = PBCreateImageAtURL(atlasURL);
        SKTexture *atlas = [SKTexture textureWithCGImage:atlasPixels];
        _titleArt = PBTextureAtURL(titleURL);
        NSDictionary *layout = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:layoutURL] options:0 error:NULL];
        _nineSliceInsets = layout[@"nineSliceInsets"];
        CGFloat width = [layout[@"canvas"][0] doubleValue], height = [layout[@"canvas"][1] doubleValue];
        NSMutableDictionary *textures = [NSMutableDictionary dictionary];
        NSDictionary *slots = layout[@"slots"];
        for (NSString *name in slots) {
            NSArray *slot = slots[name];
            NSMutableArray *states = [NSMutableArray array];
            for (NSInteger row = 0; row < 5; row++) {
                CGFloat y = [layout[@"rowTop"] doubleValue] + row * [layout[@"rowStep"] doubleValue];
                CGFloat h = [layout[@"rowHeight"] doubleValue];
                CGRect rect = CGRectMake([slot[0] doubleValue] / width, 1 - (y + h) / height,
                                         [slot[1] doubleValue] / width, h / height);
                SKTexture *texture;
                if (_nineSliceInsets[name]) {
                    // Upload the exact authored cell before subdividing it: nested
                    // atlas subtextures lose their expected UVs in the overlay.
                    CGImageRef cell = PBCreateIndependentCrop(atlasPixels,
                        CGRectMake([slot[0] doubleValue], y, [slot[1] doubleValue], h));
                    texture = [SKTexture textureWithCGImage:cell];
                    CGImageRelease(cell);
                } else {
                    texture = [SKTexture textureWithRect:rect inTexture:atlas];
                }
                texture.filteringMode = SKTextureFilteringLinear;
                [states addObject:texture];
            }
            textures[name] = states;
        }
        CGImageRelease(atlasPixels);
        _textures = textures;
        [self showScreen:PBMenuHome];
    }
    return self;
}

- (void)layoutForViewSize:(CGSize)size topInset:(CGFloat)top bottomInset:(CGFloat)bottom {
    if (size.width <= 0 || size.height <= 0) return;
    _inputViewSize = size;
    CGFloat scale = size.width / 402.0;
    _logicalHeight = size.height / scale;
    _topInset = top / scale;
    _bottomInset = bottom / scale;
    [self applyChange:^{
        self.size = size;
        self->_root.xScale = self->_root.yScale = scale;
        [self rebuildNodes];
    }];
}

- (void)didChangeSize:(CGSize)oldSize {
    [super didChangeSize:oldSize];
    if (!_root || self.size.width <= 0) return;
    CGFloat scale = self.size.width / 402.0;
    _root.xScale = _root.yScale = scale;
    _logicalHeight = self.size.height / scale;
    [self render];
}

- (SKLabelNode *)label:(NSString *)text size:(CGFloat)size x:(CGFloat)x y:(CGFloat)y
                 color:(SKColor *)color parent:(SKNode *)parent {
    SKLabelNode *label = [SKLabelNode labelNodeWithFontNamed:@"AvenirNextCondensed-DemiBold"];
    label.text = text;
    label.fontSize = size;
    label.fontColor = color;
    label.verticalAlignmentMode = SKLabelVerticalAlignmentModeCenter;
    label.position = CGPointMake(x, y);
    [parent addChild:label];
    return label;
}

- (SKNode *)panel:(CGSize)size at:(CGPoint)position parent:(SKNode *)parent {
    CGPathRef outer = CGPathCreateWithRoundedRect(CGRectMake(-size.width * .5, -size.height * .5, size.width, size.height), 12, 12, NULL);
    SKSpriteNode *panel = PBPathSprite(outer, CGSizeMake(size.width + 4, size.height + 4), PBInk(), PBBrass(), 1.2);
    CGPathRelease(outer);
    panel.position = position;
    [parent addChild:panel];
    CGPathRef line = CGPathCreateWithRoundedRect(CGRectMake(-size.width * .5 + 5, -size.height * .5 + 5, size.width - 10, size.height - 10), 8, 8, NULL);
    [panel addChild:PBPathSprite(line, size, nil, [PBBrass() colorWithAlphaComponent:0.28], 0.7)];
    CGPathRelease(line);
    return panel;
}

- (PBUIKey *)key:(NSString *)art title:(NSString *)title action:(PBUIAction)action
               x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width parent:(SKNode *)parent {
    BOOL wide = title != nil;
    CGFloat height = wide ? 88 : width * 62.0 / 58.0;  // Icon keys keep their proportions.
    PBUIKey *key = [PBUIKey node];
    key.action = action;
    key.enabled = YES;
    key.states = _textures[art];
    NSAssert(key.states.count == 5, @"Missing authored button states for %@", art);
    key.position = CGPointMake(x, y);
    if (wide) {
        NSArray<NSNumber *> *caps = _nineSliceInsets[art]; // left, bottom, right, top; source pixels
        NSAssert(caps.count == 4, @"Missing nine-slice insets for %@", art);
        key.slicedFace = [[PBNineSliceFace alloc] initWithStates:key.states insets:caps size:CGSizeMake(width, height)];
        [key addChild:key.slicedFace];
    } else {
        key.face = [SKSpriteNode spriteNodeWithTexture:key.states[0] size:CGSizeMake(width, height)];
        [key addChild:key.face];
    }
    // Texture sampling and hit geometry are identical for every authored state.
    // A small indicator-sized key still takes a whole fingertip.
    CGFloat hitWidth = MAX(width * 0.96, 48);
    key.hitRect = CGRectMake(-hitWidth * 0.5, -(wide ? 28 : 30), hitWidth, wide ? 56 : 60);
    if (wide) [self label:title size:width < 150 ? 14 : 18 x:0 y:0 color:PBIvory() parent:key];
    [parent addChild:key];
    [_keys addObject:key];
    return key;
}

- (void)icon:(NSString *)art caption:(NSString *)caption action:(PBUIAction)action x:(CGFloat)x y:(CGFloat)y {
    [self key:art title:nil action:action x:x y:y width:58 parent:_menu];
    [self label:caption size:10 x:x y:y - 42 color:PBMuted() parent:_menu];
}

- (void)heading:(NSString *)text subtitle:(NSString *)subtitle height:(CGFloat)height {
    [self label:[NSString stringWithFormat:@"PINBALL  /  %@", _skinName.uppercaseString]
          size:10 x:0 y:height * 0.5 - 30 color:PBBrass() parent:_menu];
    [self label:text size:text.length > 15 ? 28 : 36 x:0 y:height * 0.5 - 78 color:PBIvory() parent:_menu];
    if (subtitle) [self label:subtitle size:11 x:0 y:height * 0.5 - 114 color:PBMuted() parent:_menu];
}

- (void)setPopupHandler:(void (^)(BOOL))popupHandler {
    _popupHandler = [popupHandler copy];
    if (_popupHandler) _popupHandler(_popupShown);  // A screen may already be up.
}

- (void)showScreen:(PBMenuScreen)screen {
    BOOL popup = screen != PBMenuPlaying;
    if (popup != _popupShown) {
        _popupShown = popup;
        if (self.popupHandler) self.popupHandler(popup);
    }
    _screen = screen;
    [self render];
}

/// SpriteKit draws on its update thread: a node
/// changed from the main thread mid-frame crashes SpriteKit's renderer (SKCRenderer). So once running,
/// changes queue here and are applied by -update:, which runs on that thread just before each draw.
- (void)applyChange:(dispatch_block_t)change {
    [_changesLock lock];
    if (!_deferChanges || _applyingChanges) change();
    else [_changes addObject:[change copy]];
    [_changesLock unlock];
}

- (BOOL)onRenderThread {
    return !_deferChanges || _applyingChanges;
}

- (void)update:(NSTimeInterval)currentTime {
    [_changesLock lock];
    _applyingChanges = YES;
    NSArray *changes = _changes.copy;
    [_changes removeAllObjects];
    for (dispatch_block_t change in changes) change();
    if (self.frameHandler) self.frameHandler(currentTime);
    [self stepEffects:_lastFrame > 0 ? MIN(MAX(currentTime - _lastFrame, 0), 1.0 / 20) : 0];
    _lastFrame = currentTime;
    _applyingChanges = NO;
    [_changesLock unlock];
}

- (void)render {
    [self applyChange:^{ [self rebuildNodes]; }];
}

- (void)rebuildNodes {
    _root.hidden = self.hidesInterface;
    [_root removeAllChildren];
    [_effects removeAllChildren];
    [_root addChild:_effects];
    [_keys removeAllObjects];
    _hud = nil;
    if (_screen == PBMenuPlaying) { [self renderHUD]; return; }
    SKSpriteNode *scrim = [SKSpriteNode spriteNodeWithColor:[PBInk() colorWithAlphaComponent:0.3]
                                                     size:CGSizeMake(402, _logicalHeight)];
    scrim.position = CGPointMake(201, _logicalHeight * 0.5);
    [_root addChild:scrim];
    CGFloat height = _screen == PBMenuHome ? 700 : _screen == PBMenuPaused ? 520 :
                     _screen == PBMenuSettings ? 610 : _screen == PBMenuHelp ? 620 :
                     _screen == PBMenuResults ? 600 : _screen == PBMenuLevels ? 700 :
                     _screen == PBMenuLevelIntro ? 560 : 440;
    CGFloat top = MAX(18, _topInset + 12), bottom = MAX(18, _bottomInset + 12);
    CGFloat available = MAX(200, _logicalHeight - top - bottom);
    _menu = [SKNode node];
    _menu.position = CGPointMake(201, bottom + available * 0.5);
    _menu.xScale = _menu.yScale = MIN(1, available / (height + 12));
    [_root addChild:_menu];
    [self panel:CGSizeMake(362, height) at:CGPointZero parent:_menu];
    // Small cabinet fasteners, part of the panel construction rather than UI symbols.
    for (NSNumber *x in @[@-167, @167]) for (NSNumber *sign in @[@-1, @1]) {
        CGPathRef dot = CGPathCreateWithEllipseInRect(CGRectMake(-2, -2, 4, 4), NULL);
        SKSpriteNode *rivet = PBPathSprite(dot, CGSizeMake(6, 6), PBBrass(), nil, 0);
        CGPathRelease(dot);
        rivet.position = CGPointMake(x.doubleValue, sign.doubleValue * (height * 0.5 - 14));
        [_menu addChild:rivet];
    }
    switch (_screen) {
        case PBMenuHome: [self renderHome]; break;
        case PBMenuPaused: [self renderPause]; break;
        case PBMenuSettings: [self renderSettings]; break;
        case PBMenuHelp: [self renderHelp]; break;
        case PBMenuResults: [self renderResults]; break;
        case PBMenuLevels: [self renderLevels]; break;
        case PBMenuLevelIntro: [self renderLevelIntro]; break;
        case PBMenuConfirmHome:
        case PBMenuConfirmRestart: [self renderConfirmation]; break;
        default: break;
    }
}

- (void)renderHome {
    [self label:@"THE ARCADE COLLECTION" size:10 x:0 y:310 color:PBBrass() parent:_menu];
    [self label:@"PINBALL" size:52 x:0 y:263 color:PBIvory() parent:_menu];
    [self label:@"A LITTLE SKILL. A LOT OF PINBALL." size:11 x:0 y:222 color:PBMuted() parent:_menu];
    [self panel:CGSizeMake(156, 156) at:CGPointMake(0, 116) parent:_menu];
    SKSpriteNode *hero = [SKSpriteNode spriteNodeWithTexture:_titleArt size:CGSizeMake(144, 144)];
    hero.position = CGPointMake(0, 116);
    [_menu addChild:hero];
    if (_levelStars) {
        [self label:[NSString stringWithFormat:@"LEVEL %ld OF %lu", (long)_currentLevel + 1, (unsigned long)_levelStars.count]
              size:13 x:0 y:12 color:PBIvory() parent:_menu];
        [self label:@"STARS EARNED" size:10 x:0 y:-32 color:PBBrass() parent:_menu];
        [self label:[NSString stringWithFormat:@"%ld / %lu", (long)_totalStars, (unsigned long)_levelStars.count * 3]
              size:28 x:0 y:-61 color:PBIvory() parent:_menu];
    } else {
        [self label:[NSString stringWithFormat:@"%@  /  %@", _tableName.uppercaseString, _skinName.uppercaseString]
              size:13 x:0 y:12 color:PBIvory() parent:_menu];
        [self label:@"PERSONAL BEST" size:10 x:0 y:-32 color:PBBrass() parent:_menu];
        [self label:PBScoreString(_best) size:28 x:0 y:-61 color:PBIvory() parent:_menu];
    }
    [self key:@"primary" title:@"PLAY" action:PBUIPlay x:0 y:-140 width:320 parent:_menu];
    [self icon:@"trophy" caption:@"SCORES" action:PBUILeaderboard x:-92 y:-230];
    [self icon:@"settings" caption:@"SETTINGS" action:PBUISettings x:0 y:-230];
    [self icon:@"help" caption:@"HOW TO PLAY" action:PBUIHelp x:92 y:-230];
    [self label:[NSString stringWithFormat:@"%ld BALLS  •  ONE PLAYER", (long)_ballCount]
          size:10 x:0 y:-316 color:PBMuted() parent:_menu];
}

- (void)renderLevels {
    [self heading:@"LEVELS" subtitle:[NSString stringWithFormat:@"%ld / %lu STARS", (long)_totalStars, (unsigned long)_levelStars.count * 3] height:700];
    NSInteger count = (NSInteger)_levelStars.count, pages = MAX(1, (count + kLevelsPerPage - 1) / kLevelsPerPage);
    _levelPage = MAX(0, MIN(_levelPage, pages - 1));
    for (NSInteger slot = 0; slot < kLevelsPerPage; slot++) {
        NSInteger index = _levelPage * kLevelsPerPage + slot;
        if (index >= count) break;
        CGFloat x = (slot % 3 - 1) * 112.0, y = 168.0 - (slot / 3) * 100.0;
        NSInteger stars = _levelStars[(NSUInteger)index].integerValue;
        NSString *title = [NSString stringWithFormat:@"%ld", (long)index + 1];
        PBUIKey *tile = [self key:index == _currentLevel ? @"primary" : @"secondary" title:title action:PBUISelectLevel x:x y:y width:104 parent:_menu];
        tile.tag = index;
        tile.enabled = stars >= 0;
        [tile refresh];
        if (stars < 0) continue;
        for (NSInteger s = 0; s < 3; s++) [_menu addChild:PBStar(7, CGPointMake(x + (s - 1) * 17, y - 37), s < stars)];
    }
    if (pages > 1) {
        PBUIKey *previous = [self key:@"secondary" title:@"PREV" action:PBUIPreviousPage x:-112 y:-222 width:104 parent:_menu];
        previous.enabled = _levelPage > 0;
        [previous refresh];
        PBUIKey *next = [self key:@"secondary" title:@"NEXT" action:PBUINextPage x:112 y:-222 width:104 parent:_menu];
        next.enabled = _levelPage < pages - 1;
        [next refresh];
        [self label:[NSString stringWithFormat:@"%ld / %ld", (long)_levelPage + 1, (long)pages] size:13 x:0 y:-222 color:PBMuted() parent:_menu];
    }
    [self key:@"secondary" title:@"BACK" action:PBUIBack x:0 y:-295 width:260 parent:_menu];
}

- (void)showLevelPageForLevel:(NSInteger)index {
    _levelPage = MAX(index, 0) / kLevelsPerPage;
    _selectedLevel = index;
}

- (void)renderLevelIntro {
    NSString *subtitle = [NSString stringWithFormat:@"LEVEL %ld", (long)_selectedLevel + 1];
    if (_levelIntroduces.length) subtitle = [NSString stringWithFormat:@"%@  ·  NEW: %@", subtitle, _levelIntroduces.uppercaseString];
    [self heading:_levelName.uppercaseString subtitle:subtitle height:560];
    [self label:@"YOUR GOAL" size:11 x:0 y:112 color:PBBrass() parent:_menu];
    [self label:_levelGoal size:30 x:0 y:80 color:PBIvory() parent:_menu];
    NSInteger earned = _selectedLevel < (NSInteger)_levelStars.count ? MAX(_levelStars[(NSUInteger)_selectedLevel].integerValue, 0) : 0;
    NSArray *tiers = @[ @[ @1, @"COMPLETE THE GOAL" ],
                        @[ @2, [@"SCORE " stringByAppendingString:PBScoreString(_levelTwoStarScore)] ],
                        @[ @3, [@"SCORE " stringByAppendingString:PBScoreString(_levelThreeStarScore)] ] ];
    for (NSUInteger i = 0; i < tiers.count; i++) {
        CGFloat y = 30.0 - (CGFloat)i * 30.0;
        NSInteger stars = [tiers[i][0] integerValue];
        for (NSInteger s = 0; s < stars; s++) [_menu addChild:PBStar(8, CGPointMake(-132 + s * 19, y), earned >= stars)];
        SKLabelNode *label = [self label:tiers[i][1] size:14 x:-62 y:y color:PBIvory() parent:_menu];
        label.horizontalAlignmentMode = SKLabelHorizontalAlignmentModeLeft;
    }
    [self label:_levelBest > 0 ? [@"YOUR BEST  " stringByAppendingString:PBScoreString(_levelBest)] : @"THREE BALLS. GOOD LUCK."
          size:11 x:0 y:-58 color:PBMuted() parent:_menu];
    [self key:@"primary" title:@"PLAY" action:PBUIPlay x:0 y:-124 width:320 parent:_menu];
    [self key:@"secondary" title:@"BACK" action:PBUIBack x:0 y:-212 width:260 parent:_menu];
}

- (void)renderPause {
    [self heading:@"PAUSED" subtitle:_levelGoal ? [@"GOAL: " stringByAppendingString:_levelGoal] : @"YOUR BALL IS WAITING." height:520];
    [self label:PBScoreString(_score) size:28 x:0 y:82 color:PBIvory() parent:_menu];
    [self key:@"primary" title:@"RESUME" action:PBUIResume x:0 y:-6 width:320 parent:_menu];
    [self icon:@"settings" caption:@"SETTINGS" action:PBUISettings x:-92 y:-100];
    [self icon:@"restart" caption:@"RESTART" action:PBUIRestart x:0 y:-100];
    [self icon:@"close" caption:@"END GAME" action:PBUIHome x:92 y:-100];
    [self key:@"secondary" title:@"HOW TO PLAY" action:PBUIHelp x:0 y:-196 width:260 parent:_menu];
}

- (void)settingLabel:(NSString *)title detail:(NSString *)detail y:(CGFloat)y {
    SKLabelNode *label = [self label:title size:18 x:-132 y:y + 12 color:PBIvory() parent:_menu];
    label.horizontalAlignmentMode = SKLabelHorizontalAlignmentModeLeft;
    label = [self label:detail size:11 x:-132 y:y - 12 color:PBMuted() parent:_menu];
    label.horizontalAlignmentMode = SKLabelHorizontalAlignmentModeLeft;
}

- (void)renderSettings {
    [self heading:@"SETTINGS" subtitle:@"MAKE YOURSELF AT HOME." height:610];
    [self settingLabel:@"SOUND" detail:@"Table effects & fanfares" y:110];
    PBUIKey *sound = [self key:@"secondary" title:_soundEnabled ? @"ON" : @"OFF"
                       action:PBUISound x:106 y:110 width:108 parent:_menu];
    sound.selected = _soundEnabled; [sound refresh];
    [self settingLabel:@"HAPTICS" detail:@"Feel every bounce & launch" y:20];
    PBUIKey *haptics = [self key:@"secondary" title:_hapticsEnabled ? @"ON" : @"OFF"
                         action:PBUIHaptics x:106 y:20 width:108 parent:_menu];
    haptics.selected = _hapticsEnabled;
    [haptics refresh];
    [self settingLabel:_skinName.uppercaseString detail:@"Table finish" y:-70];
    [self key:@"secondary" title:@"CHANGE" action:PBUINextSkin x:106 y:-70 width:108 parent:_menu];
    [self key:@"primary" title:@"DONE" action:PBUIBack x:0 y:-218 width:320 parent:_menu];
    [self label:@"CHANGES ARE SAVED AUTOMATICALLY" size:9 x:0 y:-271 color:PBMuted() parent:_menu];
}

- (void)renderHelp {
    [self heading:@"HOW TO PLAY" subtitle:@"LAUNCH. AIM. KEEP IT ALIVE." height:620];
    NSArray *steps = @[@[@"01  LAUNCH", @"Hold anywhere to charge. Release to launch."],
                       @[@"02  FLIP", @"Tap anywhere. The ball chooses the flipper."],
                       @[@"03  NUDGE", @"Give your phone a shove. Too much will tilt."],
                       @[@"04  BUILD YOUR SCORE", @"Complete lanes & targets. Chase multiball."],
                       @[@"05  KEEP GOING", @"Three balls. Bonus is counted after each drain."]];
    for (NSUInteger i = 0; i < steps.count; i++) {
        CGFloat y = 124.0 - (CGFloat)i * 64.0;
        SKLabelNode *title = [self label:steps[i][0] size:17 x:-138 y:y color:PBIvory() parent:_menu];
        title.horizontalAlignmentMode = SKLabelHorizontalAlignmentModeLeft;
        SKLabelNode *detail = [self label:steps[i][1] size:12 x:-138 y:y - 25 color:PBMuted() parent:_menu];
        detail.horizontalAlignmentMode = SKLabelHorizontalAlignmentModeLeft;
    }
    [self key:@"primary" title:@"GOT IT" action:PBUIBack x:0 y:-239 width:320 parent:_menu];
}

- (void)renderLevelResults {
    [self heading:_resultGoalMet ? @"LEVEL COMPLETE" : @"NOT THIS TIME"
         subtitle:[NSString stringWithFormat:@"%@  /  GOAL: %@", _levelName.uppercaseString, _levelGoal] height:600];
    for (NSInteger s = 0; s < 3; s++) {
        [_menu addChild:PBStar(s == 1 ? 28 : 22, CGPointMake((s - 1) * 62, s == 1 ? 142 : 134), s < _resultStars)];
    }
    [self label:PBScoreString(_score) size:40 x:0 y:82 color:_newRecord ? PBRed() : PBIvory() parent:_menu];
    [self label:_newRecord ? @"NEW LEVEL BEST" : [@"LEVEL BEST  " stringByAppendingString:PBScoreString(_best)]
          size:11 x:0 y:46 color:PBBrass() parent:_menu];
    if (_resultGoalMet && _hasNextLevel) {
        [self key:@"primary" title:@"NEXT LEVEL" action:PBUINextLevel x:0 y:-22 width:320 parent:_menu];
        [self key:@"secondary" title:@"PLAY AGAIN" action:PBUIPlay x:0 y:-104 width:260 parent:_menu];
    } else {
        [self key:@"primary" title:@"TRY AGAIN" action:PBUIPlay x:0 y:-40 width:320 parent:_menu];
    }
    [self icon:@"trophy" caption:@"SCORES" action:PBUILeaderboard x:-92 y:-196];
    [self icon:@"back" caption:@"LEVELS" action:PBUILevels x:0 y:-196];
    [self icon:@"settings" caption:@"SETTINGS" action:PBUISettings x:92 y:-196];
}

- (void)renderResults {
    if (_levelStars) { [self renderLevelResults]; return; }
    [self heading:@"GAME OVER" subtitle:_newRecord ? @"NEW PERSONAL BEST" : @"NICE RUN. GO AGAIN."
             height:600];
    [self label:PBScoreString(_score) size:44 x:0 y:106 color:_newRecord ? PBRed() : PBIvory() parent:_menu];
    [self label:@"PERSONAL BEST" size:10 x:0 y:48 color:PBBrass() parent:_menu];
    [self label:PBScoreString(_best) size:20 x:0 y:20 color:PBIvory() parent:_menu];
    [self key:@"primary" title:@"PLAY AGAIN" action:PBUIPlay x:0 y:-61 width:320 parent:_menu];
    [self icon:@"trophy" caption:@"SCORES" action:PBUILeaderboard x:-92 y:-161];
    [self icon:@"back" caption:@"MAIN MENU" action:PBUIHome x:0 y:-161];
    [self icon:@"settings" caption:@"SETTINGS" action:PBUISettings x:92 y:-161];
    [self label:@"ONE MORE GAME?" size:11 x:0 y:-257 color:PBMuted() parent:_menu];
}

- (void)renderConfirmation {
    BOOL restart = _screen == PBMenuConfirmRestart;
    [self heading:restart ? @"START AGAIN?" : @"END THIS GAME?" subtitle:nil height:440];
    [self label:@"This run will not be saved to the leaderboard." size:12 x:0 y:66 color:PBMuted() parent:_menu];
    [self label:restart ? @"Start fresh with three balls." : @"Your personal best stays safe."
          size:12 x:0 y:42 color:PBMuted() parent:_menu];
    [self key:@"primary" title:restart ? @"RESTART" : @"END GAME" action:PBUIConfirm x:0 y:-29 width:320 parent:_menu];
    [self key:@"secondary" title:@"KEEP PLAYING" action:PBUICancel x:0 y:-119 width:320 parent:_menu];
}

- (void)renderHUD {
    _hud = [PBGameHUD node];
    _hud.table = self.tableDefinition;
    [_hud layoutForViewSize:CGSizeMake(402, _logicalHeight) topInset:_topInset bottomInset:_bottomInset];
    [_root addChild:_hud];
    PBGameViewLayout layout = PBGameViewLayoutMake(CGSizeMake(402, _logicalHeight), _topInset, _bottomInset);
    PBUIKey *pause = [self key:@"pause" title:nil action:PBUIPause
                            x:CGRectGetMidX(layout.pause) y:_logicalHeight - CGRectGetMidY(layout.pause)
                        width:44 parent:_root];
    pause.face.size = CGSizeMake(44, 44);
    [pause refresh];
    pause.name = @"hud.pause";
    CGFloat hitSize = MAX(44, 44 * 402 / _inputViewSize.width);
    pause.hitRect = CGRectMake(-hitSize * .5, -hitSize * .5, hitSize, hitSize);
    pause.zPosition = 10;
    [self updateScore:_score best:_best ball:_ball ballCount:_ballCount];
}

typedef struct { CGFloat r, g, b; } PBTint;
static const PBTint PBGold = {1, .74, .22}, PBAmber = {1, .52, .12}, PBCoral = {1, .40, .26},
                    PBTeal = {.38, .88, .86}, PBWarmWhite = {1, .93, .80};

static CGFloat PBRandom(CGFloat low, CGFloat high) { return low + (high - low) * arc4random_uniform(10001) / 10000.0; }

/// A white particle shape recoloured in its own alpha: white-hot inside `core` of its radius,
/// the tint beyond. Baked once, so sprites need no colour blending and previews match.
- (SKTexture *)particle:(NSString *)name tint:(PBTint)tint core:(CGFloat)core {
    NSString *key = [NSString stringWithFormat:@"%@ %.2f %.2f %.2f %.2f", name, tint.r, tint.g, tint.b, core];
    SKTexture *texture = _particleTextures[key];
    if (texture) return texture;
    NSURL *url = [_bundle URLForResource:name withExtension:@"png" subdirectory:@"GameData/Effects"];
    NSAssert(url, @"Missing particle texture %@", name);
    CGImageRef shape = PBCreateImageAtURL(url);
    size_t w = CGImageGetWidth(shape), h = CGImageGetHeight(shape);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), shape);
    CGContextSetBlendMode(c, kCGBlendModeSourceAtop);
    const CGFloat stops[12] = { 1, 1, 1, 1,  1, 1, 1, 1,  tint.r, tint.g, tint.b, 1 };
    const CGFloat locations[3] = { 0, core * .5, MAX(core, .05) };
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, stops, locations, 3);
    CGPoint centre = CGPointMake(w * .5, h * .5);
    CGContextDrawRadialGradient(c, gradient, centre, 0, centre, w * .5, kCGGradientDrawsAfterEndLocation);
    CGImageRef image = CGBitmapContextCreateImage(c);
    texture = [SKTexture textureWithCGImage:image];
    texture.filteringMode = SKTextureFilteringLinear;
    _particleTextures[key] = texture;
    CGImageRelease(image);
    CGGradientRelease(gradient);
    CGContextRelease(c);
    CGColorSpaceRelease(space);
    CGImageRelease(shape);
    return texture;
}

- (PBParticle *)emit:(NSString *)name tint:(PBTint)tint core:(CGFloat)core size:(CGFloat)size
                  at:(CGPoint)at life:(CGFloat)life {
    PBParticle *p = [PBParticle spriteNodeWithTexture:[self particle:name tint:tint core:core]
                                                 size:CGSizeMake(size, size)];
    p.position = at;
    p.life = life;
    p.scale0 = p.scale1 = p.alpha0 = 1;
    p.growth = 1;
    [_effects addChild:p];
    [p step:0];
    return p;
}

/// A soft bloom that swells and goes, under the rest of the burst.
- (void)flash:(NSString *)name tint:(PBTint)tint size:(CGFloat)size at:(CGPoint)at life:(CGFloat)life {
    // A white core at partial alpha greys over the dark field, so a bloom is tinted throughout.
    PBParticle *p = [self emit:name tint:tint core:0 size:size at:at life:life];
    p.scale0 = .45; p.scale1 = 1.15; p.growth = .5; p.alpha0 = .95;
    p.zRotation = PBRandom(0, 2 * M_PI);
    p.zPosition = -1;
}

- (void)ring:(PBTint)tint size:(CGFloat)size at:(CGPoint)at life:(CGFloat)life {
    PBParticle *p = [self emit:@"circle_02" tint:tint core:0 size:size at:at life:life];
    p.scale0 = .3; p.alpha0 = .85; p.hold = .15;
}

/// Thin streaks flying outward along their length, within `range` around `direction`.
- (void)streaks:(NSInteger)count tint:(PBTint)tint length:(CGFloat)length speed:(CGFloat)speed
             at:(CGPoint)at direction:(CGFloat)direction range:(CGFloat)range {
    for (NSInteger i = 0; i < count; i++) {
        CGFloat angle = direction + PBRandom(-.5, .5) * range, v = speed * PBRandom(.55, 1);
        PBParticle *p = [self emit:@"trace_06" tint:tint core:.35 size:length * PBRandom(.7, 1.1)
                                at:CGPointMake(at.x + cos(angle) * 6, at.y + sin(angle) * 6) life:PBRandom(.22, .36)];
        p.zRotation = angle - M_PI_2;
        p.velocity = CGVectorMake(cos(angle) * v, sin(angle) * v);
        p.drag = 5;
        p.scale1 = .35;
        p.hold = .3;
    }
}

/// Twinkling stars thrown out and falling, the reward that lingers after the hit.
- (void)stars:(NSInteger)count tint:(PBTint)tint size:(CGFloat)size speed:(CGFloat)speed at:(CGPoint)at {
    for (NSInteger i = 0; i < count; i++) {
        CGFloat angle = PBRandom(0, 2 * M_PI), v = speed * PBRandom(.5, 1);
        PBParticle *p = [self emit:@"star_06" tint:tint core:.4 size:size * PBRandom(.7, 1.15)
                                at:at life:PBRandom(.42, .62)];
        p.velocity = CGVectorMake(cos(angle) * v, sin(angle) * v + speed * .25);
        p.gravity = 320; p.drag = 2.2;
        p.spin = PBRandom(-6, 6);
        p.scale1 = .25; p.hold = .35;
    }
}

- (void)burst:(PBImpactStyle)style at:(CGPoint)at {
    switch (style) {
        case PBImpactBumper:
            [self flash:@"circle_05" tint:PBGold size:114 at:at life:.18];
            [self ring:PBGold size:129 at:at life:.34];
            [self emit:@"star_08" tint:PBWarmWhite core:.12 size:78 at:at life:.2].zRotation = PBRandom(0, M_PI);
            [self streaks:6 tint:PBAmber length:36 speed:300 at:at direction:0 range:2 * M_PI];
            [self stars:7 tint:PBGold size:27 speed:210 at:at];
            break;
        case PBImpactSling:
            [self emit:@"star_08" tint:PBAmber core:.12 size:63 at:at life:.15].zRotation = PBRandom(0, M_PI);
            [self streaks:7 tint:PBAmber length:33 speed:300 at:at direction:0 range:2 * M_PI];
            [self stars:2 tint:PBGold size:20 speed:150 at:at];
            break;
        case PBImpactDropTarget: {
            PBParticle *smash = [self emit:@"scorch_02" tint:PBAmber core:.12 size:93 at:at life:.3];
            smash.scale0 = .55; smash.scale1 = 1.2; smash.spin = PBRandom(-3, 3);
            [self ring:PBCoral size:96 at:at life:.3];
            [self streaks:8 tint:PBCoral length:33 speed:280 at:at direction:0 range:2 * M_PI];
            [self stars:4 tint:PBAmber size:22 speed:170 at:at];
            break;
        }
        case PBImpactStandup: {
            PBParticle *flare = [self emit:@"star_09" tint:PBGold core:.12 size:87 at:at life:.28];
            flare.scale0 = .4; flare.growth = .35;
            [self ring:PBGold size:75 at:at life:.28];
            [self stars:5 tint:PBGold size:22 speed:170 at:at];
            break;
        }
        case PBImpactScoop: {
            // The swirl turns and tightens as the scoop takes the ball, motes drawn into it.
            PBParticle *swirl = [self emit:@"twirl_01" tint:PBTeal core:.2 size:105 at:at life:.5];
            swirl.scale0 = 1.3; swirl.scale1 = .35; swirl.spin = -9; swirl.hold = .35;
            [self flash:@"circle_05" tint:PBTeal size:87 at:at life:.45];
            for (NSInteger i = 0; i < 7; i++) {
                CGFloat angle = PBRandom(0, 2 * M_PI), r = PBRandom(30, 42);
                PBParticle *mote = [self emit:@"star_06" tint:PBTeal core:.4 size:18
                                           at:CGPointMake(at.x + cos(angle) * r, at.y + sin(angle) * r) life:.32];
                mote.velocity = CGVectorMake(-cos(angle) * r / .32, -sin(angle) * r / .32);
                mote.scale1 = .4; mote.hold = .5;
            }
            break;
        }
        case PBImpactKickback: {
            // The outlane post fires the ball straight back up the lane.
            PBParticle *blast = [self emit:@"muzzle_01" tint:PBAmber core:.12 size:117 at:at life:.3];
            blast.anchorPoint = CGPointMake(.5, .18);
            blast.scale0 = .4; blast.scale1 = 1.1; blast.growth = .4; blast.hold = .2;
            [self flash:@"circle_05" tint:PBAmber size:81 at:at life:.2];
            [self streaks:9 tint:PBAmber length:39 speed:380 at:at direction:M_PI_2 range:.8];
            break;
        }
        case PBImpactRollover: {
            PBParticle *twinkle = [self emit:@"star_06" tint:PBGold core:.45 size:42 at:at life:.32];
            twinkle.scale0 = .35; twinkle.growth = .35; twinkle.spin = 4; twinkle.hold = .3;
            break;
        }
        case PBImpactWall:
            [self flash:@"circle_05" tint:PBWarmWhite size:30 at:at life:.1];
            [self streaks:4 tint:PBWarmWhite length:22 speed:200 at:at direction:0 range:2 * M_PI];
            break;
        case PBImpactAward:
            [self flash:@"circle_05" tint:PBGold size:165 at:at life:.25];
            [self ring:PBGold size:195 at:at life:.45];
            [self ring:PBAmber size:126 at:at life:.36];
            [self emit:@"star_09" tint:PBGold core:.12 size:120 at:at life:.3];
            [self stars:14 tint:PBGold size:30 speed:280 at:at];
            break;
    }
}

/// Bursts are cheap sprites, but a pop-bumper rally must not pile up without bound.
static const NSUInteger kMaxParticles = 180;

- (void)showImpactAtPoint:(CGPoint)point style:(PBImpactStyle)style points:(int64_t)points {
    if (_screen != PBMenuPlaying) return;
    CGPoint at = [self logicalPoint:point];
    [self applyChange:^{
    if (self->_effects.children.count > kMaxParticles) return;
    [self burst:style at:at];
    if (points > 0) {
        SKSpriteNode *score = [PBGameHUD flyingScoreForPoints:points];
        PBParticle *number = [PBParticle spriteNodeWithTexture:score.texture size:score.size];
        number.name = score.name;
        number.position = at;
        number.zPosition = 5;
        number.life = .85;
        // Rises about 58 points, easing out, as it grows in and then fades.
        number.velocity = CGVectorMake(0, 240);
        number.drag = 4;
        number.scale0 = .5; number.scale1 = 1; number.growth = .12;
        number.alpha0 = 1; number.hold = .6;
        [self->_effects addChild:number];
        [number step:0];
    }
    }];
}

- (void)stepEffects:(CGFloat)dt {
    for (SKNode *node in _effects.children.copy) {
        if ([node isKindOfClass:PBParticle.class] && ![(PBParticle *)node step:dt]) [node removeFromParent];
    }
}

- (void)showMessage:(NSString *)message {
    _message = message;
}

- (void)updateScore:(int64_t)score best:(int64_t)best ball:(NSInteger)ball
         ballCount:(NSInteger)ballCount {
    _score = score; _best = best; _ball = ball; _ballCount = ballCount;
    [self applyChange:^{
    [self->_hud updateScore:score goal:self.levelTarget progress:self.levelProgress kind:self.levelGoalKind ?: @"score"];
    }];
}

- (CGPoint)logicalPoint:(CGPoint)point {
    CGFloat scale = _inputViewSize.width / 402.0;
    return CGPointMake(point.x / scale, (_inputViewSize.height - point.y) / scale);
}

- (BOOL)key:(PBUIKey *)key contains:(CGPoint)point {
    return CGRectContainsPoint(key.hitRect, [key convertPoint:point fromNode:_root]);
}

- (BOOL)pointerBegan:(id)pointer atPoint:(CGPoint)point {
    if (self.hidden) return NO;
    CGPoint logical = [self logicalPoint:point];
    // The render thread replaces these keys when it rebuilds a screen.
    [_changesLock lock];
    NSArray<PBUIKey *> *keys = _keys.copy;
    PBUIKey *pressed = nil;
    for (PBUIKey *key in keys.reverseObjectEnumerator) {
        if (key.enabled && [self key:key contains:logical]) { pressed = key; break; }
    }
    [_changesLock unlock];
    if (pressed) {
        [_capturedPointers addObject:pointer];
        [_pressedKeys setObject:pressed forKey:pointer];
        pressed.pressed = YES; [pressed refresh];
        return YES;
    }
    if (_screen != PBMenuPlaying) { [_capturedPointers addObject:pointer]; return YES; }
    return NO;
}

- (BOOL)pointerMoved:(id)pointer atPoint:(CGPoint)point {
    if (![_capturedPointers containsObject:pointer]) return NO;
    PBUIKey *key = [_pressedKeys objectForKey:pointer];
    if (key) { key.pressed = [self key:key contains:[self logicalPoint:point]]; [key refresh]; }
    return YES;
}

- (BOOL)pointerEnded:(id)pointer atPoint:(CGPoint)point cancelled:(BOOL)cancelled {
    if (![_capturedPointers containsObject:pointer]) return NO;
    PBUIKey *key = [_pressedKeys objectForKey:pointer];
    BOOL activate = key && key.parent && key.enabled && !cancelled && [self key:key contains:[self logicalPoint:point]];
    key.pressed = NO; [key refresh];
    [_pressedKeys removeObjectForKey:pointer];
    [_capturedPointers removeObject:pointer];
    if (activate && (key.action == PBUIPreviousPage || key.action == PBUINextPage)) {
        _levelPage += key.action == PBUINextPage ? 1 : -1;
        [self render];
    } else if (activate && self.actionHandler) {
        if (key.action == PBUISelectLevel) _selectedLevel = key.tag;
        self.actionHandler(key.action);
    }
    return YES;
}

- (void)cancelPointers {
    [_changesLock lock];
    NSArray<PBUIKey *> *keys = _keys.copy;
    [_changesLock unlock];
    for (PBUIKey *key in keys) { key.pressed = NO; [key refresh]; }
    [_pressedKeys removeAllObjects];
    [_capturedPointers removeAllObjects];
}

@end
