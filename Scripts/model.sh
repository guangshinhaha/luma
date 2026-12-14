#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .local
cd .local
fetch() {
    if [[ ! -f "$2" ]]; then
        curl --retry 3 -fL "$1" -o "$2.part"
        echo "$3  $2.part" | shasum -a 256 -c -
        mv "$2.part" "$2"
    fi
    echo "$3  $2" | shasum -a 256 -c -
}
fetch https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/d7f544eead698dbd1f15126ef60b45a1e1933222/Qwen3-1.7B-Q4_K_M.gguf Luma.gguf b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897
fetch https://github.com/ggml-org/llama.cpp/archive/refs/tags/b6000.tar.gz source.tgz 9be103102d597a9820a525158f91d349ba84e19e12a9177bd591b67c82d2fc0f
[[ -d llama.cpp-b6000 ]] || tar xzf source.tgz
cd llama.cpp-b6000
export MACOSX_DEPLOYMENT_TARGET=14.0
flags="-ffile-prefix-map=$PWD=llama.cpp"
cmake -S . -B build -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 "-DCMAKE_C_FLAGS=$flags" "-DCMAKE_CXX_FLAGS=$flags" -DBUILD_SHARED_LIBS=OFF -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_NATIVE=OFF -DLLAMA_BUILD_COMMON=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build build --target llama -j 4
clang++ -std=c++17 -O3 -Iinclude -Iggml/include ../../Scripts/infer.cpp $(find build -name '*.a') -framework Accelerate -framework Metal -framework MetalKit -framework Foundation -o ../infer
cp LICENSE ../llama-license.txt
