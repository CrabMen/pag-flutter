//
//  TGFlutterPageRender.h
//  Tgclub
//
//  Created by 黎敬茂 on 2021/11/25.
//  Copyright © 2021 Tencent. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <Flutter/Flutter.h>

NS_ASSUME_NONNULL_BEGIN

#define EventStart @"onAnimationStart"
#define EventEnd @"onAnimationEnd"
#define EventCancel @"onAnimationCancel"
#define EventRepeat @"onAnimationRepeat"

typedef void(^FrameUpdateCallback)(void);

typedef void(^PAGEventCallback)(NSString *);

/**
 Pag纹理渲染类
 */
@interface TGFlutterPagRender : NSObject<FlutterTexture>

///当前pag的size
@property(nonatomic, readonly) CGSize size;

@property (nonatomic, strong)NSNumber* textureId;

- (instancetype)init;

- (void)setUpWithPagData:(NSData*)pagData
                       progress:(double)initProgress
            frameUpdateCallback:(FrameUpdateCallback)frameUpdateCallback
                  eventCallback:(PAGEventCallback)eventCallback;

- (void)startRender;

- (void)stopRender;

- (void)pauseRender;

- (void)invalidateDisplayLink;

- (void)clearSurface;

- (void)clearPagState;

- (void)setProgress:(double)progress;

- (void)setRepeatCount:(int)repeatCount;

- (NSArray<NSString *> *)getLayersUnderPoint:(CGPoint)point;

///替换图片
/// @param layerName 图层名称
/// @param imageData 图片数据
- (BOOL)replaceImageWithLayerName:(NSString*)layerName imageData:(NSData*)imageData;

///更新文本图层
/// @param layerName 图层名称
/// @param text 文本内容
/// @param color 文本颜色
/// @param fontSize 字体大小
/// @param isBold 是否加粗
- (BOOL)updateTextLayer:(NSString*)layerName
                   text:(NSString*)text
             fontFamily:(NSString*)fontFamily
                 isBold:(BOOL)isBold
               fontSize:(CGFloat)fontSize;



@end

NS_ASSUME_NONNULL_END
