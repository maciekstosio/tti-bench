#import "Startup.h"
#import "CModule.h"
#import "CppModule.hpp"
#import "ObjcWorker.h"
#import "OrderFilesIOS-Swift.h"

// The startup path runs on two threads. The main-thread calls below and the
// blocks dispatched to a concurrent queue race with each other. Which of them
// lands where in the temporal trace is up to the scheduler, so no two runs are
// guaranteed to produce the same trace. The dispatch group is only there to
// make membership deterministic: every function has run by the time this
// returns, so the profile is written with all of them in it.
extern "C" __attribute__((noinline)) void startup_sequence(void) {
    ObjcWorker *worker = [ObjcWorker new];
    engine::Pipeline pipeline;

    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t queue =
        dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);

    dispatch_group_async(group, queue, ^{
        ObjcWorker *bgWorker = [ObjcWorker new];
        engine::Pipeline bgPipeline;
        bgPipeline.cppStage18();
    });
    dispatch_group_async(group, queue, ^{
        ObjcWorker *bgWorker = [ObjcWorker new];
        engine::Pipeline bgPipeline;
        [bgWorker objcStep26:1 withFlag:YES];
    });
    dispatch_group_async(group, queue, ^{
        ObjcWorker *bgWorker = [ObjcWorker new];
        engine::Pipeline bgPipeline;
        c_fn_17();
    });
    dispatch_group_async(group, queue, ^{
        ObjcWorker *bgWorker = [ObjcWorker new];
        engine::Pipeline bgPipeline;
        [SwiftWork swiftStep18];
    });

    c_fn_29();
    [worker objcStep10:1];
    [SwiftWork swiftStep05];
    pipeline.cppStage11();
    c_fn_19();
    pipeline.cppStage22();
    [worker objcStep24];
    [SwiftWork swiftStep23];

    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
}

// Runs only after the profile has been written. None of these may ever
// appear in the order file.
extern "C" __attribute__((noinline)) void post_dump_sequence(void) {
    ObjcWorker *worker = [ObjcWorker new];
    engine::Pipeline pipeline;
    [worker objcStep12];
    [SwiftWork swiftStep27];
    c_fn_18();
    [SwiftWork swiftStep20];
    pipeline.cppStage27();
    pipeline.cppStage10();
    [worker objcStep05:1 withFlag:YES];
    c_fn_11();
    pipeline.cppStage03();
    [SwiftWork swiftStep17];
    [worker objcStep20:1 withFlag:YES];
    pipeline.cppStage12();
    [worker objcStep25:1];
    c_fn_22();
    pipeline.cppStage20();
    c_fn_27();
    [worker objcStep16:1];
    [SwiftWork swiftStep00];
    [SwiftWork swiftStep24];
    [worker objcStep07:1];
    [SwiftWork swiftStep16];
    c_fn_10();
    [worker objcStep06];
    c_fn_00();
    pipeline.cppStage01();
    [SwiftWork swiftStep29];
    c_fn_20();
    pipeline.cppStage14();
    pipeline.cppStage21();
    pipeline.cppStage04();
    [worker objcStep11:1 withFlag:YES];
    [SwiftWork swiftStep04];
    c_fn_04();
    c_fn_14();
    [worker objcStep01:1];
    c_fn_15();
    pipeline.cppStage09();
    c_fn_03();
    c_fn_06();
    pipeline.cppStage23();
    pipeline.cppStage02();
    [worker objcStep00];
    [SwiftWork swiftStep09];
    [SwiftWork swiftStep02];
    pipeline.cppStage29();
    c_fn_05();
    c_fn_21();
    c_fn_01();
    pipeline.cppStage08();
    pipeline.cppStage00();
    [SwiftWork swiftStep28];
    [SwiftWork swiftStep06];
    pipeline.cppStage19();
    [SwiftWork swiftStep13];
    [worker objcStep04:1];
    [SwiftWork swiftStep14];
    pipeline.cppStage15();
    c_fn_07();
    [SwiftWork swiftStep11];
    c_fn_08();
    [SwiftWork swiftStep12];
    [SwiftWork swiftStep25];
    [worker objcStep29:1 withFlag:YES];
    [worker objcStep18];
    c_fn_25();
    c_fn_12();
    c_fn_13();
    [worker objcStep17:1 withFlag:YES];
    [SwiftWork swiftStep07];
    pipeline.cppStage07();
    pipeline.cppStage05();
    [SwiftWork swiftStep19];
    pipeline.cppStage16();
    pipeline.cppStage06();
    [SwiftWork swiftStep15];
    c_fn_24();
    [SwiftWork swiftStep10];
    [SwiftWork swiftStep21];
    pipeline.cppStage26();
    c_fn_16();
    [worker objcStep22:1];
    [worker objcStep03];
    [SwiftWork swiftStep26];
    pipeline.cppStage28();
    [worker objcStep28:1];
    [worker objcStep27];
    [worker objcStep08:1 withFlag:YES];
    [worker objcStep14:1 withFlag:YES];
    c_fn_28();
    pipeline.cppStage13();
    pipeline.cppStage25();
    [worker objcStep15];
    [SwiftWork swiftStep08];
    c_fn_26();
    [worker objcStep21];
    c_fn_09();
    [worker objcStep02:1 withFlag:YES];
    c_fn_02();
    [SwiftWork swiftStep03];
    [worker objcStep13:1];
    pipeline.cppStage24();
    [worker objcStep23:1 withFlag:YES];
    c_fn_23();
    pipeline.cppStage17();
    [worker objcStep19:1];
    [SwiftWork swiftStep22];
    [SwiftWork swiftStep01];
    [worker objcStep09];
}
