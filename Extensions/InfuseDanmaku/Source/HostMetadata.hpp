#pragma once
#import "HostReader.hpp"

// Infuse 8.5.1 method tables confirm modelContainer -> currentItem -> vfsItem
// -> metadata, with seriesName/seasonNumber/episodeNumber on VFSMetadataAsset.
// Runtime presence and signatures are still checked; no KVC or ivar access.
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

static id IFDMetadataObject(id object, NSString *field) {
    return [object isKindOfClass:NSDictionary.class]?object[field]:IFDMetadataValue(object,field);
}

static NSDictionary<NSString *,NSString *> *IFDHostMetadata(id controller) {
    if(!controller)return @{};
    id model=IFDMetadataObject(controller,@"modelContainer");
    id item=IFDMetadataObject(model,@"currentItem");
    id vfs=IFDMetadataObject(item,@"vfsItem")?:item;
    id asset=IFDMetadataObject(vfs,@"metadata");
    // The current item's verified metadata takes priority over unrelated
    // player helpers so the bounded fallback traversal cannot crowd it out.
    NSMutableArray *objects=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for(id object in @[asset?:NSNull.null,vfs?:NSNull.null,item?:NSNull.null,model?:NSNull.null,controller]){
        if(object==NSNull.null||[object isKindOfClass:NSString.class]||[object isKindOfClass:NSNumber.class]||[object isKindOfClass:NSArray.class]||[seen containsObject:object])continue;
        [seen addObject:object];[objects addObject:object];
    }
    NSMutableDictionary *values=[NSMutableDictionary new];
    NSArray *fields=@[@"seriesName",@"seriesTitle",@"showTitle",@"originalTitle",@"title",@"episodeTitle",
                      @"filename",@"fileName",@"seasonNumber",@"episodeNumber",@"year"];
    NSArray *edges=@[@"modelContainer",@"currentItem",@"vfsItem",@"metadata",@"player",@"mediaItem",@"videoItem",@"item",@"file"];
    for(NSUInteger index=0;index<objects.count && index<20;++index){
        id object=objects[index];
        for(NSString *field in fields){
            id raw=[object isKindOfClass:NSDictionary.class]?object[field]:IFDMetadataValue(object,field);
            NSString *text=[raw isKindOfClass:NSString.class]?raw:[raw isKindOfClass:NSNumber.class]?[raw stringValue]:nil;
            if(!text.length || text.length>512 || [text containsString:@"://"])continue;
            if([field.lowercaseString containsString:@"filename"] || [text hasPrefix:@"/"])
                text=text.lastPathComponent;
            text=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if(text.length && text.length<=200){
                NSString *prefix=object==asset?@"current":[NSString stringWithFormat:@"%lu",(unsigned long)index];
                values[[prefix stringByAppendingFormat:@".%@",field]]=text;
            }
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
