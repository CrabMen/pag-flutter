//
//  TGFlutterPageRender.m
//  Tgclub
//
//  Created by 黎敬茂 on 2021/11/25.
//  Copyright © 2021 Tencent. All rights reserved.
//

#import "TGFlutterPagRender.h"
#import "TGFlutterWorkerExecutor.h"
#import <OpenGLES/EAGL.h>
#import <OpenGLES/ES2/gl.h>
#import <OpenGLES/ES2/glext.h>
#import <CoreVideo/CoreVideo.h>
#import <UIKit/UIKit.h>
#include <libpag/PAGPlayer.h>
#include <chrono>
#include <mutex>

@interface TGFlutterPagRender()

@property(nonatomic, strong)PAGSurface *surface;

@property(nonatomic, strong)PAGPlayer* player;

@property(nonatomic, strong)PAGFile* pagFile;

@property(nonatomic, assign)double initProgress;

@property(nonatomic, assign)BOOL endEvent;


@end

static int64_t GetCurrentTimeUS() {
  static auto START_TIME = std::chrono::high_resolution_clock::now();
  auto now = std::chrono::high_resolution_clock::now();
  auto ns = std::chrono::duration_cast<std::chrono::nanoseconds>(now - START_TIME);
  return static_cast<int64_t>(ns.count() * 1e-3);
}

@implementation TGFlutterPagRender
{
    FrameUpdateCallback _frameUpdateCallback;
    PAGEventCallback _eventCallback;
    CADisplayLink *_displayLink;
    int _lastUpdateTs;
    int _repeatCount;
    int64_t start;
    int64_t _currRepeatCount;
}

- (CVPixelBufferRef)copyPixelBuffer {
    
    int64_t duration = [_player duration];
    if(duration <= 0){
        duration = 1;
    }

    int64_t timestamp = GetCurrentTimeUS();
    if(start <= 0){
        start = timestamp;
    }
    auto count = (timestamp - start) / duration;
    double value = 0;
    if (_repeatCount >= 0 && count >= _repeatCount) {
        value = 1;
        if(!_endEvent){
            _endEvent = YES;
            _eventCallback(EventEnd);
        }
    } else {
        _endEvent = NO;
        double playTime = (timestamp - start) % duration;
        value = static_cast<double>(playTime) / duration;
        if (_currRepeatCount < count) {
            _currRepeatCount = count;
            _eventCallback(EventRepeat);
        }
    }
    [_player setProgress:value];
    [_player flush];
    CVPixelBufferRef target = [_surface getCVPixelBuffer];
    CVBufferRetain(target);
    return target;
}

- (instancetype)init
{
    if (self = [super init]) {
        _textureId = @-1;
    }
    return self;
}

- (void)setUpWithPagData:(NSData*)pagData
                       progress:(double)initProgress
            frameUpdateCallback:(FrameUpdateCallback)frameUpdateCallback
                  eventCallback:(PAGEventCallback)eventCallback
{
    _frameUpdateCallback = frameUpdateCallback;
    _eventCallback = eventCallback;
    _initProgress = initProgress;
    if(pagData){
        if ([[TGFlutterWorkerExecutor sharedInstance] enableMultiThread]) {
            // 防止setup和release、dealloc并行争抢
            @synchronized(self) {
                if(self){
                    [self setUpPlayerWithPagData:pagData];
                }
            }
        } else{
            [self setUpPlayerWithPagData:pagData];
        }
    }
}

- (void) setUpPlayerWithPagData:(NSData*)pagData
{
    _pagFile = [PAGFile Load:pagData.bytes size:pagData.length];
    if (!_player) {
        _player = [[PAGPlayer alloc] init];
    }
    [_player setComposition:_pagFile];
    _surface = [PAGSurface MakeOffscreen:CGSizeMake(_pagFile.width, _pagFile.height)];
    [_player setSurface:_surface];
    [_player setProgress: _initProgress];
    [_player flush];
    _frameUpdateCallback();
}

- (void)startRender
{
    if (!_displayLink) {
        _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(update)];
        [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    }
    if(start <= 0){
       start = GetCurrentTimeUS();
    }
    _eventCallback(EventStart);
}

- (void)stopRender
{
    if (_displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
    [_player setProgress:_initProgress];
    [_player flush];
    _frameUpdateCallback();
    if(!_endEvent){
        _endEvent = YES;
        _eventCallback(EventEnd);
    }
    _eventCallback(EventCancel);
}

- (void)pauseRender{
    if (_displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
}
- (void)setRepeatCount:(int)repeatCount{
    _repeatCount = repeatCount;
}

- (void)setProgress:(double)progress{
    [_player setProgress:progress];
    [_player flush];
    _frameUpdateCallback();
}

- (NSArray<NSString *> *)getLayersUnderPoint:(CGPoint)point{
    NSArray<PAGLayer*>* layers = [_player getLayersUnderPoint:point];
    NSMutableArray<NSString *> *layerNames = [[NSMutableArray alloc] init];
    for (PAGLayer *layer in layers) {
        [layerNames addObject:layer.layerName];
    }
    return layerNames;
}

///替换名称
- (BOOL)replaceImageWithLayerName:(NSString*)layerName imageData:(NSData*)imageData {
    if (!_pagFile || !layerName || !imageData) {
        return NO;
    }
    int numLayers = [_pagFile numLayers];
    BOOL found = NO;
    for (int i = 0; i < numLayers; i++) {
        PAGLayer* layer = [_pagFile getLayerAt:i];
        if ([layer isKindOfClass:[PAGImageLayer class]] && [layer.layerName isEqualToString:layerName]) {
            UIImage* img = [UIImage imageWithData:imageData];
            if (!img) continue;
            CGImageRef cgImage = img.CGImage;
            if (!cgImage) continue;
            PAGImage* pagImage = [PAGImage FromCGImage:cgImage];
            [(PAGImageLayer*)layer setImage:pagImage];
            found = YES;
        }
    }
    if (found) {
        [_player flush];
        _frameUpdateCallback();
    }
    return found;
}

///
- (BOOL)updateTextLayer:(NSString*)layerName
                   text:(NSString*)text
              textColor:(UIColor*)color
               fontSize:(CGFloat)fontSize
                 isBold:(BOOL)isBold
{
    if (!_pagFile || !layerName) return NO;
    int numLayers = [_pagFile numLayers];
    BOOL found = NO;
    for (int i = 0; i < numLayers; i++) {
        PAGLayer* layer = [_pagFile getLayerAt:i];
        if ([layer isKindOfClass:[PAGTextLayer class]] && [layer.layerName isEqualToString:layerName]) {
            PAGTextLayer* textLayer = (PAGTextLayer*)layer;
            // 1. 设置文字内容
            if (text) {
                [textLayer setText:text];
            }
            // 2. 设置颜色
            if (color) {
                CGFloat r, g, b, a;
                [color getRed:&r green:&g blue:&b alpha:&a];
                CocoaColor* pagColor = [[CocoaColor alloc] initWithRed:r green:g blue:b alpha:a];
                [textLayer setFillColor:pagColor];
            }
            // 3. 设置字体大小
            if (fontSize > 0) {
                [textLayer setFontSize:fontSize];
            }
            // 4. 设置字重
            PAGFont* font = [textLayer font];
            NSString* fontFamily = font.family;
            NSString* fontStyle = isBold ? @"bold" : @"regular";
            PAGFont* newFont = [PAGFont FontWithFamily:fontFamily style:fontStyle];
            [textLayer setFont:newFont];

            found = YES;
        }
    }
    if (found) {
        [_player flush];
        _frameUpdateCallback();
    }
    return found;
}


- (CGSize)size{
    return CGSizeMake(_pagFile.width, _pagFile.height);
}

- (void)update
{
    _frameUpdateCallback();
}

- (void)invalidateDisplayLink {
    if (_displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
}

- (void)clearSurface {
    if (_surface) {
        if ([[TGFlutterWorkerExecutor sharedInstance] enableMultiThread]) {
            @synchronized(self) {
                if (_surface){
                    [_surface freeCache];
                    [_surface clearAll];
                }
            }
        } else{
            [_surface freeCache];
            [_surface clearAll];
        }
    }
}

/// 清除Pagrender时序
- (void)clearPagState {
    if ([[TGFlutterWorkerExecutor sharedInstance] enableMultiThread]) {
        @synchronized(self) {
            start = -1;
            _endEvent = NO;
        }
    } else{
        start = -1;
        _endEvent = NO;
    }
}

- (void)dealloc {
    _frameUpdateCallback = nil;
    _eventCallback = nil;
    _surface = nil;
    _pagFile = nil;
    _player = nil;
}
@end
