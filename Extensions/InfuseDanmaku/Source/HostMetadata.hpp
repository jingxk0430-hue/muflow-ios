#pragma once
#import "HostReader.hpp"

// These are bounded, ABI-checked candidates, not a claim about Infuse's private
// runtime. Unknown/missing properties are skipped; no KVC or ivar access.
static id IFDMetadataValue(id object, NSString *name) {
    @try {
        SEL selector=NSSelectorFromString(name);
        NSMethodSignature *signature=[object methodSignatureForSelector:selector];
        if(!signature || signature.numberOfArguments!=2) return nil;
        const char *type=signature.methodReturnType;
        while(*type&&std::strchr("rnNoORV",*type))++type;
        switch(*type) {
            case '@': return ((id(*)(id,SEL))objc_msgSend)(object,selector);
            case 'q': return @(((long long(*)(id,SEL))objc_msgSend)(object,selector));
            case 'Q': return @(((unsigned long long(*)(id,SEL))objc_msgSend)(object,selector));
            case 'i': return @(((int(*)(id,SEL))objc_msgSend)(object,selector));
            case 'I': return @(((unsigned int(*)(id,SEL))objc_msgSend)(object,selector));
            default: return nil;
        }
    } @catch(__unused NSException *e) {return nil;}
}

static NSDictionary<NSString *,NSString *> *IFDHostMetadata(id controller) {
    if(!controller)return @{};
    NSMutableArray *objects=[NSMutableArray arrayWithObject:controller];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    [seen addObject:controller];
    NSMutableDictionary *values=[NSMutableDictionary new];
    NSArray *fields=@[@"seriesTitle",@"showTitle",@"originalTitle",@"title",@"episodeTitle",
                      @"filename",@"fileName",@"seasonNumber",@"episodeNumber",@"year"];
    NSArray *edges=@[@"modelContainer",@"player",@"currentItem",@"mediaItem",@"videoItem",@"item",@"file",@"metadata"];
    for(NSUInteger index=0;index<objects.count && index<20;++index){
        id object=objects[index];
        for(NSString *field in fields){
            id raw=[object isKindOfClass:NSDictionary.class]?object[field]:IFDMetadataValue(object,field);
            NSString *text=[raw isKindOfClass:NSString.class]?raw:[raw isKindOfClass:NSNumber.class]?[raw stringValue]:nil;
            if(!text.length || text.length>512 || [text containsString:@"://"])continue;
            if([field.lowercaseString containsString:@"filename"] || [text hasPrefix:@"/"])
                text=text.lastPathComponent;
            text=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if(text.length && text.length<=200)values[[NSString stringWithFormat:@"%lu.%@",(unsigned long)index,field]]=text;
        }
        // Only the basename crosses the bridge; never include server/user paths.
        id fileURL=IFDMetadataValue(object,@"fileURL");
        if([fileURL isKindOfClass:NSURL.class] && ((NSURL *)fileURL).lastPathComponent.length<=200)
            values[[NSString stringWithFormat:@"%lu.filename",(unsigned long)index]]=((NSURL *)fileURL).lastPathComponent;
        for(NSString *edge in edges){
            id child=[object isKindOfClass:NSDictionary.class]?object[edge]:IFDMetadataValue(object,edge);
            if(child && ![child isKindOfClass:NSString.class] && ![child isKindOfClass:NSNumber.class] &&
               ![child isKindOfClass:NSArray.class] && ![seen containsObject:child] && objects.count<20){
                [seen addObject:child];[objects addObject:child];
            }
        }
    }
    return values;
}
