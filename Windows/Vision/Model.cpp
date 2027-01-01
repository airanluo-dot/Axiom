#include "Vision.h"
#include "ModelLock.h"
#include <onnxruntime_cxx_api.h>
#include <fstream>
#include <mutex>
#include <sstream>

namespace axvision {
Bytes verified(Path const& path,std::string const& expected,size_t count) {
    std::ifstream source(path,std::ios::binary|std::ios::ate);
    if (!source || source.tellg()!=std::streamoff(count)) throw std::runtime_error("Missing or incomplete offline model file: "+path.filename().string());
    Bytes data(count);
    source.seekg(0);
    if(!source.read(reinterpret_cast<char*>(data.data()),std::streamsize(count)) || sha256(data)!=expected)
        throw std::runtime_error("Offline model checksum failure: "+path.filename().string());
    return data;
}
namespace {
int repeated(std::vector<int> const& ids) {
    auto end=ids.size();
    for(size_t width=1;width<=std::min<size_t>(end/8,64);++width) {
        auto begin=ids.begin()+static_cast<ptrdiff_t>(end-8*width);
        if(std::equal(begin+width,ids.end(),begin)) return static_cast<int>(width);
    }
    return 0;
}

struct Network {
    Ort::Env env{ORT_LOGGING_LEVEL_ERROR,"AxiomFormula"};
    Ort::Session encoder{nullptr}, decoder{nullptr};
    std::vector<std::string> tokens;
    explicit Network(Path const& dir) {
        env.DisableTelemetryEvents();
        auto tokenData=verified(dir/"tokens.txt",lock::tokensSHA,lock::tokensBytes);
        std::istringstream stream(std::string(tokenData.begin(),tokenData.end()));
        for(std::string t;std::getline(stream,t);) tokens.push_back(std::move(t));
        if(tokens.size()!=50000 || tokens.at(0)!="<s>" || tokens.at(2)!="</s>") throw std::runtime_error("Incompatible tokenizer");
        Ort::SessionOptions settings;
        settings.SetIntraOpNumThreads(4);
        settings.SetInterOpNumThreads(1);
        settings.SetExecutionMode(ExecutionMode::ORT_SEQUENTIAL);
        settings.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
        settings.AddConfigEntry("session.intra_op.allow_spinning","0");
        auto load=[&](char const* name,std::string const& hash,size_t count) {
            auto bytes=verified(dir/name,hash,count);
            return Ort::Session(env,bytes.data(),bytes.size(),settings);
        };
        encoder=load("encoder.onnx",lock::encoderSHA,lock::encoderBytes);
        decoder=load("decoder.onnx",lock::decoderSHA,lock::decoderBytes);
    }
};
}

Json formula(Path const& directory,std::vector<float>& pixels,int limit,double timeout,Clock::time_point start) {
    if(pixels.size()!=768*768 || limit<1 || limit>1024 || !(timeout>0 && timeout<=120))
        throw std::runtime_error("Invalid recognition dimensions or budget");
    static std::mutex mutex;
    std::scoped_lock guard(mutex);
    auto loading=Clock::now();
    // Initialization verifies the exact buffers passed to ONNX Runtime.
    // No file is reopened between validation and model deserialization.
    static Network net(directory);
    Json record={{"modelName","PP-FormulaNet_plus-L"},{"modelRevision",lock::revision},
        {"modelLockSHA256",lock::sha},{"runtime",std::string("ONNX Runtime CPU ")+OrtGetApiBase()->GetVersionString()},
        {"modelLoadMilliseconds",elapsed(loading)},{"encoderCallAttempted",false},{"encoderCallCompleted",false}};
    std::vector<double> times;
    std::vector<int> ids;
    std::vector<std::string> tokens;
    std::string termination="deadline";
    auto expired=[&]{ return elapsed(start)>=1000*timeout; };
    try {
        if(!expired()) {
            auto mem=Ort::MemoryInfo::CreateCpu(OrtArenaAllocator,OrtMemTypeDefault);
            int64_t shape[]={1,1,768,768};
            auto input=Ort::Value::CreateTensor<float>(mem,pixels.data(),pixels.size(),shape,4);
            char const* encoderInput[]={"image"};
            char const* encoderOutputs[]={"cross_k","cross_v"};
            record["encoderCallAttempted"]=true;
            auto then=Clock::now();
            auto cross=net.encoder.Run(Ort::RunOptions{nullptr},encoderInput,&input,1,encoderOutputs,2);
            record["encoderMilliseconds"]=elapsed(then);
            record["encoderCallCompleted"]=true;
            // Each input starts with an empty self-attention cache, even if
            // the last prediction ended early. Only immutable weights persist.
            int64_t tokenShape[]={1,1}, emptyShape[]={8,1,16,0,32}, previous=0;
            float empty=0;
            Ort::Value inputs[]={
                Ort::Value::CreateTensor<int64_t>(mem,&previous,1,tokenShape,2),
                Ort::Value::CreateTensor<float>(mem,&empty,0,emptyShape,5),
                Ort::Value::CreateTensor<float>(mem,&empty,0,emptyShape,5),
                std::move(cross[0]),std::move(cross[1])
            };
            char const* names[]={"input_ids","past_self_k","past_self_v","cross_k","cross_v"};
            char const* outputs[]={"logits","present_self_k","present_self_v"};
            termination="maximum-steps";
            for(int step=0;step<limit;++step) {
                if(expired()){termination="deadline";break;}
                then=Clock::now();
                auto decoded=net.decoder.Run(Ort::RunOptions{nullptr},names,inputs,5,outputs,3);
                times.push_back(elapsed(then));
                auto shapeInfo=decoded[0].GetTensorTypeAndShapeInfo();
                if(shapeInfo.GetElementCount()!=net.tokens.size() || shapeInfo.GetElementType()!=ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT)
                    throw std::runtime_error("Decoder result does not match the vocabulary");
                auto scores=decoded[0].GetTensorData<float>();
                auto best=std::max_element(scores,scores+net.tokens.size());
                if(!std::isfinite(*best)) throw std::runtime_error("Non-finite formula prediction");
                previous=static_cast<int64_t>(best-scores);
                ids.push_back(static_cast<int>(previous));tokens.push_back(net.tokens.at(static_cast<size_t>(previous)));
                if(previous==2){termination="end-token";break;}
                if(auto period=repeated(ids)) {
                    record["repetitionPeriod"]=period;
                    termination="repetition-limit"; break;
                }
                inputs[1]=std::move(decoded[1]); inputs[2]=std::move(decoded[2]);
            }
        }
    } catch(std::exception const& e) {
        termination="error";record["failure"]=e.what();
    }
    record["termination"]=termination;
    record["tokenIDs"]=ids; record["rawTokenStrings"]=tokens;
    record["decoderStepMilliseconds"]=times;
    record["elapsedMilliseconds"]=elapsed(start);
    return record;
}
}
