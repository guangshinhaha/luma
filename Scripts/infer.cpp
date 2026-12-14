#include "llama.h"
#include <iostream>
#include <iterator>
#include <vector>

// One inference per process. No listener, command interpreter or access to app tools.
int main(int argc, char **argv) {
    if (argc != 2) return 1;
    std::string prompt((std::istreambuf_iterator<char>(std::cin)), {});
    llama_backend_init();
    auto mp = llama_model_default_params();
    mp.n_gpu_layers = 99;
    auto model = llama_model_load_from_file(argv[1], mp);
    if (!model) return 2;
    auto vocab = llama_model_get_vocab(model);
    std::vector<llama_token> ids(7168);
    int count = llama_tokenize(vocab, prompt.data(), prompt.size(), ids.data(), ids.size(), true, true);
    if (count <= 0) return 3;
    auto cp = llama_context_default_params();
    cp.n_ctx = count + 1024;
    cp.n_batch = 512;
    auto ctx = llama_init_from_model(model, cp);
    if (!ctx) return 4;
    auto sampler = llama_sampler_chain_init(llama_sampler_chain_default_params());
    llama_sampler_chain_add(sampler, llama_sampler_init_penalties(80, 1.07f, 0, 0));
    llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20));
    llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.85f, 1));
    llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.55f));
    llama_sampler_chain_add(sampler, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    for (int i=0; i<count; i+=512)
        if (llama_decode(ctx, llama_batch_get_one(ids.data()+i, std::min(count-i,512)))) return 5;
    int result = 6;
    for (int i=0; i<1024; ++i) {
        auto token = llama_sampler_sample(sampler, ctx, -1);
        if (llama_vocab_is_eog(vocab, token)) { result = 0; break; }
        char bytes[512];
        int n = llama_token_to_piece(vocab, token, bytes, sizeof(bytes), 0, false);
        if (n < 0) return 5;
        std::cout.write(bytes,n).flush();
        if (llama_decode(ctx, llama_batch_get_one(&token, 1))) return 5;
    }
    llama_sampler_free(sampler);
    llama_free(ctx);
    llama_model_free(model);
    llama_backend_free();
    return result;
}
