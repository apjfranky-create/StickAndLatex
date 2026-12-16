#include "OCR.h"
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <string>
#include <vector>

int recognize_tokens(const char *directory, float *rgb, int32_t *result, int capacity) {
    try {
        using namespace std::chrono;
        static Ort::Env env(ORT_LOGGING_LEVEL_ERROR, "FormulaSnip");
        Ort::SessionOptions opt;
        opt.SetIntraOpNumThreads(3);
        opt.SetInterOpNumThreads(1);
        opt.AddConfigEntry("session.intra_op.allow_spinning", "0");
        const auto path = std::string(directory);
        Ort::Session encoder(env,(path+"/encoder_model.onnx").c_str(),opt);
        Ort::Session decoder(env,(path+"/decoder_model.onnx").c_str(),opt);
        auto cpu = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
        int64_t dims[] = {1,3,384,384};
        auto pix = Ort::Value::CreateTensor<float>(cpu,rgb,3*384*384,dims,4);
        const char *img[] = {"pixel_values"}, *context[] = {"last_hidden_state"};
        const char *tokens[]={"input_ids","encoder_hidden_states"}, *logits[]={"logits"};
        auto encoded = encoder.Run(Ort::RunOptions{nullptr},img,&pix,1,context,1);
        Ort::Value inputs[2] = {Ort::Value{nullptr},std::move(encoded[0])};
        std::vector<int64_t> ids{1};
        ids.reserve(capacity+1);
        auto end = steady_clock::now() + seconds(14);
        for(int i=0;i<capacity;i++) {
            if(steady_clock::now() > end) return -2;
            int64_t shape[] = {1,static_cast<int64_t>(ids.size())};
            inputs[0] = Ort::Value::CreateTensor<int64_t>(cpu,ids.data(),ids.size(),shape,2);
            auto output = decoder.Run(Ort::RunOptions{nullptr},tokens,inputs,2,logits,1);
            auto info = output[0].GetTensorTypeAndShapeInfo();
            auto n = info.GetShape().back();
            if(n!=1868 || info.GetElementCount()<1868) return -1;
            auto last = output[0].GetTensorData<float>() + info.GetElementCount() - n;
            auto token = std::max_element(last,last+n)-last;
            if(token==2) return i;
            if(token<5) return -1;
            ids.push_back(token);
            result[i] = (int32_t)token;
        }
        return -2;
    } catch(const std::exception &e) {
        std::fprintf(stderr,"ONNX Runtime error: %s\n",e.what());
        return -1;
    } catch(...) {return -1;}
}
