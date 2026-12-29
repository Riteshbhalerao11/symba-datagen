# Use an official Ubuntu as a parent image
FROM ubuntu:20.04

# Set environment variables to non-interactive to avoid issues with some packages
ENV DEBIAN_FRONTEND=noninteractive

# Update the package list and install the necessary packages
RUN apt-get update && \
    apt-get install -y software-properties-common && \
    add-apt-repository ppa:ubuntu-toolchain-r/test && \
    apt-get update && \
    apt-get install -y gcc-9 g++-9 gfortran-9 && \
    apt-get install -y libgsl-dev libgslcblas0 texlive texlive-luatex dvipng coreutils imagemagick && \
    apt-get install -y qtbase5-dev qtchooser qt5-qmake qtbase5-dev-tools && \
    apt-get install -y cmake git && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# Set the environment variables for compilers
ENV CC=gcc-9
ENV CXX=g++-9
ENV FC=gfortran-9

# Clone the MARTY repository and install it
RUN git clone https://github.com/docbrown1955/marty-public.git && \
    cd marty-public && \
    git checkout 1.6-beta && \
    mkdir build && \
    cd build && \
    cmake .. -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr/local && \
    make && \
    make install && \
    # Clean up to reduce image size
    cd ../.. && \
    rm -rf marty-public

ENV PATH=$PATH:/usr/local/bin
ENV CPATH=$CPATH:/usr/local/include
ENV C_INCLUDE_PATH=$C_INCLUDE_PATH:/usr/local/include
ENV LIBRARY_PATH=$LIBRARY_PATH:/usr/local/lib
ENV LD_LIBRARY_PATH=$LD_LIBRARY_PATH:/usr/local/lib
