#include "juce_WebGPUContext.h"

#include <webgpu/wgpu.h>
#include <Foundation/Foundation.h>
#include <QuartzCore/CAMetalLayer.h>
#import <AppKit/AppKit.h>

namespace juce
{
    [[nodiscard]] static WGPUAdapter requestAdapterSync(WGPUInstance instance,
                                                        WGPURequestAdapterOptions const * options) {
        // A simple structure holding the local information shared with the
        // onAdapterRequestEnded callback.
        struct UserData {
            WGPUAdapter adapter = nullptr;
            bool requestEnded = false;
        };
        UserData userData;

        // Callback called by wgpuInstanceRequestAdapter when the request returns
        // This is a C++ lambda function, but could be any function defined in the
        // global scope. It must be non-capturing (the brackets [] are empty) so
        // that it behaves like a regular C function pointer, which is what
        // wgpuInstanceRequestAdapter expects (WebGPU being a C API). The workaround
        // is to convey what we want to capture through the pUserData pointer,
        // provided as the last argument of wgpuInstanceRequestAdapter and received
        // by the callback as its last argument.
        auto onAdapterRequestEnded = [](WGPURequestAdapterStatus status, WGPUAdapter adapter, char const * message, void * pUserData) {
            UserData& userData = *reinterpret_cast<UserData*>(pUserData);
            if (status == WGPURequestAdapterStatus_Success) {
                userData.adapter = adapter;
            } else {
                std::cout << "Could not get WebGPU adapter: " << message << std::endl;
            }
            userData.requestEnded = true;
        };

        // Call to the WebGPU request adapter procedure
        wgpuInstanceRequestAdapter(
            instance /* equivalent of navigator.gpu */,
            options,
            onAdapterRequestEnded,
            (void*)&userData
        );

        jassert(userData.requestEnded);

        return userData.adapter;
    }

    [[nodiscard]] WGPUDevice requestDeviceSync(WGPUAdapter adapter,
                                               WGPUDeviceDescriptor const * descriptor) {
        struct UserData {
            WGPUDevice device = nullptr;
            bool requestEnded = false;
        };
        UserData userData;

        auto onDeviceRequestEnded = [](WGPURequestDeviceStatus status, WGPUDevice device, char const * message, void * pUserData) {
            UserData& userData = *reinterpret_cast<UserData*>(pUserData);
            if (status == WGPURequestDeviceStatus_Success) {
                userData.device = device;
            } else {
                std::cout << "Could not get WebGPU device: " << message << std::endl;
            }
            userData.requestEnded = true;
        };

        wgpuAdapterRequestDevice(
            adapter,
            descriptor,
            onDeviceRequestEnded,
            (void*)&userData
        );

        jassert(userData.requestEnded);

        return userData.device;
    }

    void inspectAdapter(WGPUAdapter adapter) {
        WGPUSupportedLimits supportedLimits = {};
        supportedLimits.nextInChain = nullptr;

        bool success = wgpuAdapterGetLimits(adapter, &supportedLimits);

        if (success) {
            DBG("Adapter limits:");
            DBG(" - maxTextureDimension1D: " + juce::String{supportedLimits.limits.maxTextureDimension1D});
            DBG(" - maxTextureDimension2D: " + juce::String{supportedLimits.limits.maxTextureDimension2D});
            DBG(" - maxTextureDimension3D: " + juce::String{supportedLimits.limits.maxTextureDimension3D});
            DBG(" - maxTextureArrayLayers: " + juce::String{supportedLimits.limits.maxTextureArrayLayers});
            DBG("");
        }

        WGPUAdapterProperties properties = {};
        properties.nextInChain = nullptr;
        wgpuAdapterGetProperties(adapter, &properties);

        DBG("Adapter properties:");
        DBG(" - vendorID: " << juce::String{properties.vendorID});
        if (properties.vendorName) DBG(" - vendorName: " << properties.vendorName);
        if (properties.architecture) DBG(" - architecture: " << properties.architecture);
        DBG(" - deviceID: " << juce::String{properties.deviceID});
        if (properties.name) DBG(" - name: " << properties.name);
        if (properties.driverDescription) DBG(" - driverDescription: " << properties.driverDescription);
        DBG("");
    }

    void inspectDevice(WGPUDevice device) {
        std::vector<WGPUFeatureName> features;
        size_t featureCount = wgpuDeviceEnumerateFeatures(device, nullptr);
        features.resize(featureCount);
        wgpuDeviceEnumerateFeatures(device, features.data());

        WGPUSupportedLimits limits = {};
        limits.nextInChain = nullptr;

        bool success = wgpuDeviceGetLimits(device, &limits);

        if (success) {
            DBG("Device limits:");
            DBG(" - maxTextureDimension1D: " << juce::String{limits.limits.maxTextureDimension1D});
            DBG(" - maxTextureDimension2D: " << juce::String{limits.limits.maxTextureDimension2D});
            DBG(" - maxTextureDimension3D: " << juce::String{limits.limits.maxTextureDimension3D});
            DBG(" - maxTextureArrayLayers: " << juce::String{limits.limits.maxTextureArrayLayers});
            DBG("");
        }
    }

    WebGPUContext::WebGPUContext()
    {
        WGPUInstanceDescriptor descriptor = {};
        descriptor.nextInChain = nullptr;
        instance = wgpuCreateInstance(&descriptor);

        if (!instance)
        {
            DBG("Could not initialise WebGPU!");
            jassertfalse;
        }

        DBG("Requesting WGPU adapter...");
        WGPURequestAdapterOptions adapterOptions = {};
        adapterOptions.nextInChain = nullptr;
        adapter = requestAdapterSync(instance, &adapterOptions);
        inspectAdapter(adapter);

        WGPUDeviceDescriptor deviceDesc = {};
        deviceDesc.nextInChain = nullptr;
        deviceDesc.label = "My Device"; // anything works here, that's your call
        deviceDesc.requiredFeatureCount = 0; // we do not require any specific feature
        deviceDesc.requiredLimits = nullptr; // we do not require any specific limit
        deviceDesc.defaultQueue.nextInChain = nullptr;
        deviceDesc.defaultQueue.label = "The default queue";
        deviceDesc.deviceLostCallback = nullptr;
        device = requestDeviceSync(adapter, &deviceDesc);
        inspectDevice(device);

        queue = wgpuDeviceGetQueue(device);
        auto onQueueWorkDone = [](WGPUQueueWorkDoneStatus status, void* /* pUserData */) {
            DBG("Queued work finished with status: " << status);
        };
        wgpuQueueOnSubmittedWorkDone(queue, onQueueWorkDone, nullptr /* pUserData */);
        WGPUCommandBufferDescriptor cmdBufferDescriptor = {};
        cmdBufferDescriptor.nextInChain = nullptr;
        cmdBufferDescriptor.label = "Command buffer";
        WGPUCommandEncoderDescriptor encoderDesc = {};
        encoderDesc.nextInChain = nullptr;
        encoderDesc.label = "My command encoder";
        encoder = wgpuDeviceCreateCommandEncoder(device, &encoderDesc);
        WGPUCommandBuffer command = wgpuCommandEncoderFinish(encoder, &cmdBufferDescriptor);

        DBG("Submitting command...");
        wgpuQueueSubmit(queue, 1, &command);
        DBG("...submitted!");
        wgpuCommandBufferRelease(command);
    }

    WebGPUContext::~WebGPUContext()
    {
        detach();
        wgpuQueueRelease(queue);
        wgpuAdapterRelease(adapter);
        wgpuInstanceRelease(instance);
    }

    std::pair<WGPUSurfaceTexture, WGPUTextureView> WebGPUContext::GetNextSurfaceViewData()
    {
        WGPUSurfaceTexture surfaceTexture;
        wgpuSurfaceGetCurrentTexture(surface, &surfaceTexture);

        WGPUTextureViewDescriptor viewDescriptor;
        viewDescriptor.nextInChain = nullptr;
        viewDescriptor.label = "Surface texture view";
        viewDescriptor.format = wgpuTextureGetFormat(surfaceTexture.texture);
        viewDescriptor.dimension = WGPUTextureViewDimension_2D;
        viewDescriptor.baseMipLevel = 0;
        viewDescriptor.mipLevelCount = 1;
        viewDescriptor.baseArrayLayer = 0;
        viewDescriptor.arrayLayerCount = 1;
        viewDescriptor.aspect = WGPUTextureAspect_All;
        WGPUTextureView targetView = wgpuTextureCreateView(surfaceTexture.texture, &viewDescriptor);

        return { surfaceTexture, targetView };
    }

    void WebGPUContext::attachTo(juce::Component& comp)
    {
        component = &comp;

        id metal_layer = [CAMetalLayer layer];
        auto* view = static_cast<NSView*>(comp.getPeer()->getNativeHandle());
        auto* window = [view window];
        [window.contentView setWantsLayer : YES];
        [window.contentView setLayer : metal_layer];
        WGPUSurfaceDescriptorFromMetalLayer fromMetalLayer;
        fromMetalLayer.chain.next = NULL;
        fromMetalLayer.chain.sType = WGPUSType::WGPUSType_SurfaceDescriptorFromMetalLayer;
        fromMetalLayer.layer = metal_layer;

        WGPUSurfaceDescriptor surfaceDescriptor;
        surfaceDescriptor.nextInChain = &fromMetalLayer.chain;
        surfaceDescriptor.label = NULL;

        surface = wgpuInstanceCreateSurface(instance, &surfaceDescriptor);

        WGPUSurfaceConfiguration surfaceConfig = {};
        surfaceConfig.nextInChain = nullptr;
        surfaceConfig.device = device;
        surfaceConfig.format = wgpuSurfaceGetPreferredFormat(surface, adapter);
        surfaceConfig.usage = WGPUTextureUsage_RenderAttachment;
        surfaceConfig.viewFormatCount = 0;
        surfaceConfig.viewFormats = nullptr;
        surfaceConfig.alphaMode = WGPUCompositeAlphaMode_Auto;
        surfaceConfig.width = static_cast<uint32_t>(comp.getWidth());
        surfaceConfig.height = static_cast<uint32_t>(comp.getHeight());
        surfaceConfig.presentMode = WGPUPresentMode_Fifo;
        wgpuSurfaceConfigure(surface, &surfaceConfig);

        auto [ surfaceTexture, targetView ] = GetNextSurfaceViewData();
        if (!targetView) return;

        WGPURenderPassColorAttachment renderPassColorAttachment = {};
        renderPassColorAttachment.view = targetView;
        renderPassColorAttachment.loadOp = WGPULoadOp_Clear;
        renderPassColorAttachment.storeOp = WGPUStoreOp_Store;
        renderPassColorAttachment.clearValue = WGPUColor{ 0.9, 0.1, 0.2, 1.0 };

        WGPURenderPassDescriptor renderPassDesc = {};
        renderPassDesc.nextInChain = nullptr;
        renderPassDesc.colorAttachmentCount = 1;
        renderPassDesc.colorAttachments = &renderPassColorAttachment;

        WGPUCommandEncoderDescriptor encoderDesc = {};
        encoderDesc.nextInChain = nullptr;
        encoderDesc.label = "My command encoder";
        encoder = wgpuDeviceCreateCommandEncoder(device, &encoderDesc);

        WGPURenderPassEncoder renderPass = wgpuCommandEncoderBeginRenderPass(encoder, &renderPassDesc);
        // Use the render pass here (we do nothing with the render pass for now)
        wgpuRenderPassEncoderEnd(renderPass);
        wgpuRenderPassEncoderRelease(renderPass);

        WGPUCommandBufferDescriptor cmdBufferDescriptor = {};
        cmdBufferDescriptor.nextInChain = nullptr;
        cmdBufferDescriptor.label = "Command buffer";
        WGPUCommandBuffer command = wgpuCommandEncoderFinish(encoder, &cmdBufferDescriptor);
        wgpuCommandEncoderRelease(encoder); // release encoder after it's finished

        // Finally submit the command queue
        std::cout << "Submitting command..." << std::endl;
        wgpuQueueSubmit(queue, 1, &command);
        wgpuCommandBufferRelease(command);
        std::cout << "Command submitted." << std::endl;

        wgpuSurfacePresent(surface);
        wgpuTextureViewRelease(targetView);
        wgpuTextureRelease(surfaceTexture.texture);
    }
    
    void WebGPUContext::detach()
    {
        component = nullptr;
    }
} // namespace juce
