#pragma once

#include <webgpu/webgpu.h>
#include <juce_gui_basics/juce_gui_basics.h>
#include <juce_gui_basics/detail/juce_ComponentHelpers.h>

namespace juce
{
    class WebGPUContext
    {
    public:
        WebGPUContext();
        ~WebGPUContext();

        void attachTo(juce::Component& comp);
        void detach();

    private:
        std::pair<WGPUSurfaceTexture, WGPUTextureView> GetNextSurfaceViewData();

        WGPUInstance instance;
        WGPUAdapter adapter;
        WGPUDevice device;
        WGPUQueue queue;
        WGPUCommandEncoder encoder;
        WGPUSurface surface;

        juce::Component::SafePointer<Component> component;
    };
}
